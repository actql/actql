///|
using @local {type ManagedProviderPoll}

///|
priv enum Phase {
  StartRows
  Rows
  StartWatermark
  Watermark
  StartProjection
  Projection
  Terminal
}

///|
priv struct Execution {
  generated : @execution.GeneratedSequence
  sequence : @lower.PreparedSequence
  inputs : Array[@execution.ProducerRead]
  carrier_input : @lifecycle.ProducerView?
  relation_output : Bool
  row_step : Int32
  event_step : Int32
  projection_step : Int32?
  control : @bounded.Control
  limits : @storage.Limits
  storage_bytes : Int64
  max_rows : Int32
  max_value_bytes : Int32
  mut phase : Phase
  mut rows : @bridge.RowsToEventsExecution?
  mut row_events : @records.Completed?
  mut watermark : @tea.WatermarkExecution?
  mut dedupe : @tea.DedupeExecution?
  mut window : @tea.EventWindowExecution?
  mut session : @tea.SessionExecution?
  mut watermarked : @records.Completed?
  mut projection : @bridge.EventsToRowsExecution?
  progress : @bounded.StageProgress
  mut reclaimed : Bool
}

///|
fn issue() -> @connector.FixedComputeIssue {
  @connector.Execution(@execution.InputSet)
}

///|
fn fail_execution(
  value : Execution,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  value.phase = Terminal
  Ok(@local.managed_provider_failed(issue(), 0L, 0L))
}

///|
fn accepts(sequence : @execution.GeneratedSequence) -> Bool {
  let owner = @execution.generated_sequence_owner(sequence)
  let count = @execution.generated_sequence_step_count(sequence)
  if count != 1 && count != 3 {
    return false
  }
  let index = Ref(0)
  let accepted = @execution.generated_sequence_all_steps(sequence, fn(step) {
    let current = index.val
    index.val += 1
    guard @execution.generated_sequence_step_index_at(sequence, current)
      is Some(actual) else {
      return false
    }
    guard @lower.node_at(@lower.bound_preparation(owner), actual) is Some(node) else {
      return false
    }
    match (current, step) {
      (0, @lower.EventStep(_)) =>
        @lower.operation(node) == "BRIDGE.rows.to_events" ||
        (
          count == 1 &&
          (
            @lower.operation(node) == "TEA.watermark.label" ||
            @lower.operation(node) == "TEA.dedupe" ||
            @lower.operation(node) == "TEA.window.session_assign"
          )
        )
      (0, @lower.WindowStep(window)) if count == 1 =>
        @lower.window_preserves_events(window) &&
        (
          @lower.operation(node) == "TEA.window.fixed_label" ||
          @lower.operation(node) == "TEA.window.sliding_assign"
        )
      (0, @lower.CarrierProjectionStep(projection)) if count == 1 =>
        @lower.operation(node) == "BRIDGE.events.to_rows" &&
        @lower.carrier_projection_operation(projection) ==
        @carrier_projection.Events
      (1, @lower.EventStep(_)) =>
        @lower.operation(node) == "TEA.watermark.label" ||
        @lower.operation(node) == "TEA.dedupe" ||
        @lower.operation(node) == "TEA.window.session_assign"
      (1, @lower.WindowStep(window)) =>
        @lower.window_preserves_events(window) &&
        (
          @lower.operation(node) == "TEA.window.fixed_label" ||
          @lower.operation(node) == "TEA.window.sliding_assign"
        )
      (2, @lower.CarrierProjectionStep(projection)) =>
        @lower.operation(node) == "BRIDGE.events.to_rows" &&
        @lower.carrier_projection_operation(projection) ==
        @carrier_projection.Events
      _ => false
    }
  })
  accepted && index.val == count
}

///|
fn provider_capacity(
  base : @execution.ExecutionCapacity,
  storage_bytes : Int64,
) -> @execution.ExecutionCapacity? {
  if storage_bytes < 0L {
    return None
  }
  // These two already-quoted storage generations coexist with the base
  // execution. Their byte units and checked arithmetic remain Common-owned.
  guard @execution.execution_capacity_inventory_add(
      @execution.execution_capacity_execution_bytes(base),
      QuotedBytes,
      storage_bytes,
      2,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(
    @execution.execution_capacity_retained_bytes(base),
    execution,
  )
}

///|
fn discard(value : @records.Completed?) -> Bool {
  match value {
    Some(output) => @records.discard_completed(output)
    None => false
  }
}

///|
fn advance_execution(
  value : Execution,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  if quantum <= 0 || value.phase is Terminal {
    return Err(@connector.InvalidLimits)
  }
  while true {
    match value.phase {
      StartRows => {
        guard value.inputs.length() == 1 else { return fail_execution(value) }
        let started = match
          @bridge.start_rows_to_events(
            value.control,
            value.sequence,
            value.row_step,
            value.inputs[0],
            value.limits,
            value.storage_bytes,
            fn() { true },
          ) {
          Ok(execution) => execution
          Err(_) => return fail_execution(value)
        }
        value.rows = Some(started)
        value.phase = Rows
        value.progress.reset()
      }
      Rows => {
        guard value.rows is Some(active) else { return fail_execution(value) }
        match @bridge.advance_rows_to_events(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) => {
            guard value.progress.difference(progress, work)
              is Some((progress_delta, work_delta)) else {
              return fail_execution(value)
            }
            if @execution.generated_sequence_step_count(value.generated) == 1 {
              guard @records.take_completed_material(output) is Ok(material) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(
                @local.managed_provider_carrier_complete(
                  material, progress_delta, work_delta,
                ),
              )
            }
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              @records.discard_completed(output) |> ignore
              return fail_execution(value)
            }
            value.row_events = Some(output)
            value.phase = StartWatermark
            if poll is @local.Continue(work=work_delta, ..) && work_delta > 0L {
              return Ok(poll)
            }
          }
          Ok(@bridge.Failed(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(issue()),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@bridge.Stopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartWatermark => {
        let input = match value.row_events {
          Some(output) =>
            match
              @records.prepare_step_read(
                @execution.generated_sequence_owner(value.generated),
                value.event_step,
                0,
                output,
              ) {
              Ok(read) => Some(read)
              Err(_) => return fail_execution(value)
            }
          None => None
        }
        guard @lower.node_at(
            @lower.bound_preparation(
              @execution.generated_sequence_owner(value.generated),
            ),
            value.event_step,
          )
          is Some(node) else {
          return fail_execution(value)
        }
        match @lower.operation(node) {
          "TEA.watermark.label" =>
            match (input, value.carrier_input) {
              (Some(input), _) =>
                match
                  @tea.start_watermark(
                    value.control,
                    value.sequence,
                    value.event_step,
                    input,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.watermark = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              (None, Some(view)) =>
                match
                  @tea.start_watermark_view(
                    value.control,
                    value.sequence,
                    value.event_step,
                    view,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.watermark = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              _ => return fail_execution(value)
            }
          "TEA.dedupe" =>
            match (input, value.carrier_input) {
              (Some(read), _) =>
                match
                  @tea.start_dedupe(
                    value.control,
                    value.sequence,
                    value.event_step,
                    read,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.dedupe = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              (None, Some(view)) =>
                match
                  @tea.start_dedupe_view(
                    value.control,
                    value.sequence,
                    value.event_step,
                    view,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.dedupe = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              _ => return fail_execution(value)
            }
          "TEA.window.session_assign" => {
            let started = match (input, value.carrier_input) {
              (Some(input), _) =>
                @tea.start_session(
                  value.control,
                  value.sequence,
                  value.event_step,
                  input,
                  value.limits,
                  value.storage_bytes,
                  fn() { true },
                )
              (None, Some(input)) =>
                @tea.start_session_view(
                  value.control,
                  value.sequence,
                  value.event_step,
                  input,
                  value.limits,
                  value.storage_bytes,
                  fn() { true },
                )
              _ =>
                if value.relation_output && value.inputs.length() == 1 {
                  @tea.start_session_relation(
                    value.control,
                    value.sequence,
                    value.event_step,
                    value.inputs[0],
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                    output_record_limit=@execution.generated_session_output_ceiling(
                      value.generated,
                      value.event_step,
                    ),
                  )
                } else {
                  return fail_execution(value)
                }
            }
            match started {
              Ok(execution) => value.session = Some(execution)
              Err(_) => return fail_execution(value)
            }
          }
          "TEA.window.fixed_label" | "TEA.window.sliding_assign" =>
            match (input, value.carrier_input) {
              (Some(read), _) =>
                match
                  @tea.start_event_window(
                    value.control,
                    value.sequence,
                    value.event_step,
                    read,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.window = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              (None, Some(view)) =>
                match
                  @tea.start_event_window_view(
                    value.control,
                    value.sequence,
                    value.event_step,
                    view,
                    value.limits,
                    value.storage_bytes,
                    fn() { true },
                  ) {
                  Ok(execution) => value.window = Some(execution)
                  Err(_) => return fail_execution(value)
                }
              _ => return fail_execution(value)
            }
          _ => return fail_execution(value)
        }
        value.phase = Watermark
        value.progress.reset()
      }
      Watermark =>
        if value.watermark is Some(active) {
          match @tea.advance_watermark(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.Continue(progress~, work~)) => {
              guard ManagedProviderPoll::continue_stage(
                  value.progress,
                  progress,
                  work,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.Complete(output, progress~, work~)) => {
              guard value.progress.difference(progress, work)
                is Some((progress_delta, work_delta)) else {
                return fail_execution(value)
              }
              if value.projection_step is None {
                guard @records.take_completed_material(output) is Ok(material) else {
                  return fail_execution(value)
                }
                value.phase = Terminal
                return Ok(
                  @local.managed_provider_carrier_complete(
                    material, progress_delta, work_delta,
                  ),
                )
              }
              let poll = @local.managed_provider_continue(
                progress_delta, work_delta,
              )
              value.watermarked = Some(output)
              discard(value.row_events) |> ignore
              value.row_events = None
              value.phase = StartProjection
              if poll is @local.Continue(work=work_delta, ..) && work_delta > 0L {
                return Ok(poll)
              }
            }
            Ok(@tea.Failed(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressFailed(issue()),
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
            Ok(@tea.Stopped(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressStopped,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
          }
        } else if value.dedupe is Some(active) {
          match @tea.advance_dedupe(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.DedupeContinue(progress~, work~)) => {
              guard ManagedProviderPoll::continue_stage(
                  value.progress,
                  progress,
                  work,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.DedupeComplete(output, progress~, work~)) => {
              guard value.progress.difference(progress, work)
                is Some((progress_delta, work_delta)) else {
                @records.discard_completed(output) |> ignore
                return fail_execution(value)
              }
              if value.projection_step is None {
                guard @records.take_completed_material(output) is Ok(material) else {
                  return fail_execution(value)
                }
                value.phase = Terminal
                return Ok(
                  @local.managed_provider_carrier_complete(
                    material, progress_delta, work_delta,
                  ),
                )
              }
              let poll = @local.managed_provider_continue(
                progress_delta, work_delta,
              )
              value.watermarked = Some(output)
              discard(value.row_events) |> ignore
              value.row_events = None
              value.phase = StartProjection
              if poll is @local.Continue(work=work_delta, ..) && work_delta > 0L {
                return Ok(poll)
              }
            }
            Ok(@tea.DedupeFailed(failure, progress~, work~)) => {
              let failure = match failure {
                @tea.DedupeTopTie(leader, candidate) =>
                  @connector.Execution(
                    @execution.Rows(
                      value.event_step,
                      DedupeTopTie(leader, candidate),
                    ),
                  )
                _ => issue()
              }
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressFailed(failure),
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
            Ok(@tea.DedupeStopped(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressStopped,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
          }
        } else if value.window is Some(active) {
          match @tea.advance_event_window(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.EventWindowContinue(progress~, work~)) => {
              guard ManagedProviderPoll::continue_stage(
                  value.progress,
                  progress,
                  work,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.EventWindowComplete(output, progress~, work~)) => {
              guard value.progress.difference(progress, work)
                is Some((progress_delta, work_delta)) else {
                @records.discard_completed(output) |> ignore
                return fail_execution(value)
              }
              if value.projection_step is None {
                guard @records.take_completed_material(output) is Ok(material) else {
                  return fail_execution(value)
                }
                value.phase = Terminal
                return Ok(
                  @local.managed_provider_carrier_complete(
                    material, progress_delta, work_delta,
                  ),
                )
              }
              let poll = @local.managed_provider_continue(
                progress_delta, work_delta,
              )
              value.watermarked = Some(output)
              discard(value.row_events) |> ignore
              value.row_events = None
              value.phase = StartProjection
              if poll is @local.Continue(work=work_delta, ..) && work_delta > 0L {
                return Ok(poll)
              }
            }
            Ok(@tea.EventWindowFailed(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressFailed(issue()),
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
            Ok(@tea.EventWindowStopped(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressStopped,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
          }
        } else if value.session is Some(active) {
          match @tea.advance_session(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.SessionContinue(progress~, work~)) => {
              guard ManagedProviderPoll::continue_stage(
                  value.progress,
                  progress,
                  work,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.SessionComplete(output, progress~, work~)) => {
              guard value.progress.difference(progress, work)
                is Some((progress_delta, work_delta)) else {
                return fail_execution(value)
              }
              if value.projection_step is None && value.relation_output {
                let started = match
                  @bridge.start_completed_relation_to_rows(
                    value.control,
                    @execution.generated_completion_preparation(value.generated),
                    value.sequence,
                    value.event_step,
                    output,
                    value.max_rows,
                    {
                      max_nodes: value.limits.max_value_nodes,
                      max_text_bytes: value.max_value_bytes,
                      max_depth: value.limits.max_value_depth,
                      max_work: value.limits.max_work,
                    },
                    value.limits.max_workspace_slots,
                    value.max_value_bytes,
                    value.inputs,
                    control_work_limit=Some(value.limits.max_work),
                  ) {
                  Ok(execution) => execution
                  Err(_) => {
                    @records.discard_completed(output) |> ignore
                    return fail_execution(value)
                  }
                }
                value.projection = Some(started)
                value.phase = Projection
                value.progress.reset()
                // The projection now owns the completed Relation records.
                // Do not replace this handoff with the Events Bridge phase,
                // including when completion itself reported no new work.
                return Ok(
                  @local.managed_provider_continue(progress_delta, work_delta),
                )
              } else if value.projection_step is None {
                guard @records.take_completed_material(output) is Ok(material) else {
                  return fail_execution(value)
                }
                value.phase = Terminal
                return Ok(
                  @local.managed_provider_carrier_complete(
                    material, progress_delta, work_delta,
                  ),
                )
              }
              let poll = @local.managed_provider_continue(
                progress_delta, work_delta,
              )
              value.watermarked = Some(output)
              discard(value.row_events) |> ignore
              value.row_events = None
              value.phase = StartProjection
              if work_delta > 0L {
                return Ok(poll)
              }
            }
            Ok(@tea.SessionFailed(failure, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressFailed(issue()),
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              if failure
                is @tea.SessionOutput(@records.Storage(@storage.RecordLimit)) &&
                poll is @local.Failed(_, progress~, work~) {
                return Ok(
                  @local.managed_provider_failed(
                    @connector.Execution(
                      @execution.Rows(value.event_step, RowLimit),
                    ),
                    progress,
                    work,
                  ),
                )
              }
              return Ok(poll)
            }
            Ok(@tea.SessionStopped(_, progress~, work~)) => {
              guard ManagedProviderPoll::terminate_stage(
                  value.progress,
                  progress,
                  work,
                  @local.ProgressStopped,
                )
                is Some(poll) else {
                return fail_execution(value)
              }
              value.phase = Terminal
              return Ok(poll)
            }
          }
        } else {
          return fail_execution(value)
        }
      StartProjection => {
        guard value.projection_step is Some(projection_step) else {
          return fail_execution(value)
        }
        let started = match value.carrier_input {
          Some(view) =>
            match
              @bridge.start_events_view_to_rows(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                projection_step,
                view,
                value.max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.max_value_bytes,
                control_work_limit=Some(value.limits.max_work),
              ) {
              Ok(execution) => execution
              Err(_) => return fail_execution(value)
            }
          None => {
            guard value.watermarked is Some(output) else {
              return fail_execution(value)
            }
            let input = match
              @records.prepare_step_read(
                @execution.generated_sequence_owner(value.generated),
                projection_step,
                0,
                output,
              ) {
              Ok(read) => read
              Err(_) => return fail_execution(value)
            }
            match
              @bridge.start_events_to_rows(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                projection_step,
                input,
                value.max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.max_value_bytes,
                value.inputs,
                control_work_limit=Some(value.limits.max_work),
              ) {
              Ok(execution) => execution
              Err(_) => return fail_execution(value)
            }
          }
        }
        value.projection = Some(started)
        value.phase = Projection
        value.progress.reset()
      }
      Projection => {
        guard value.projection is Some(active) else {
          return fail_execution(value)
        }
        match @bridge.advance_events_to_rows(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) => {
            guard value.progress.difference(progress, work)
              is Some((progress_delta, work_delta)) else {
              return fail_execution(value)
            }
            discard(value.watermarked) |> ignore
            value.watermarked = None
            value.phase = Terminal
            return Ok(
              @local.managed_provider_complete(
                output, progress_delta, work_delta,
              ),
            )
          }
          Ok(@bridge.Failed(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(issue()),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@bridge.Stopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      Terminal => return Err(@connector.InvalidLimits)
    }
  }
  Err(issue())
}

///|
fn cleanup_execution(
  value : Execution,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if !(value.phase is Terminal) {
    return Ok(false)
  }
  if value.reclaimed {
    return Ok(true)
  }
  let mut failed = false
  if value.rows is Some(active) {
    match @bridge.cleanup_rows_to_events(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.watermark is Some(active) {
    match @tea.cleanup_watermark(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.dedupe is Some(active) {
    match @tea.cleanup_dedupe(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.window is Some(active) {
    match @tea.cleanup_event_window(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.session is Some(active) {
    match @tea.cleanup_session(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.projection is Some(active) {
    match @bridge.cleanup_events_to_rows(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  discard(value.row_events) |> ignore
  value.row_events = None
  discard(value.watermarked) |> ignore
  value.watermarked = None
  let rows_pending = match value.rows {
    Some(active) => @bridge.rows_to_events_cleanup_pending(active)
    None => false
  }
  let watermark_pending = match value.watermark {
    Some(active) => @tea.watermark_cleanup_pending(active)
    None => false
  }
  let dedupe_pending = match value.dedupe {
    Some(active) => @tea.dedupe_cleanup_pending(active)
    None => false
  }
  let window_pending = match value.window {
    Some(active) => @tea.event_window_cleanup_pending(active)
    None => false
  }
  let session_pending = match value.session {
    Some(active) => @tea.session_cleanup_pending(active)
    None => false
  }
  let projection_pending = match value.projection {
    Some(active) => @bridge.events_to_rows_cleanup_pending(active)
    None => false
  }
  if failed {
    return Err(issue())
  }
  if rows_pending ||
    watermark_pending ||
    dedupe_pending ||
    window_pending ||
    session_pending ||
    projection_pending {
    return Ok(false)
  }
  value.reclaimed = true
  Ok(true)
}

///|
pub fn provider(
  limits : @storage.Limits,
  storage_bytes : Int64,
  capacity : @execution.ExecutionCapacity,
  bounded_constructor~ : Bool = false,
) -> @local.ManagedProvider {
  @local.managed_provider_with_inputs(
    accepts,
    fn(sequence) {
      if accepts(sequence) {
        provider_capacity(capacity, storage_bytes)
      } else {
        None
      }
    },
    fn(sequence, inputs, max_rows, max_value_bytes, execution) {
      let limits = {
        ..limits,
        max_work: Int32::min(limits.max_work, execution.max_work),
      }
      if !accepts(sequence) || storage_bytes < 0L {
        return Err(@connector.InvalidLimits)
      }
      let owner = @execution.generated_sequence_owner(sequence)
      let step_count = @execution.generated_sequence_step_count(sequence)
      guard @execution.generated_sequence_step_index_at(sequence, 0)
        is Some(first_step) else {
        return Err(@connector.InvalidLimits)
      }
      let direct_session = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.operation(node) == "TEA.window.session_assign"
      let direct_watermark = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.operation(node) == "TEA.watermark.label"
      let direct_dedupe = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.operation(node) == "TEA.dedupe"
      let direct_window = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        (
          @lower.operation(node) == "TEA.window.fixed_label" ||
          @lower.operation(node) == "TEA.window.sliding_assign"
        )
      let direct_projection = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.operation(node) == "BRIDGE.events.to_rows"
      let direct_rows = step_count == 1 &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.operation(node) == "BRIDGE.rows.to_events"
      let direct_relation = direct_session &&
        @lower.node_at(@lower.bound_preparation(owner), first_step)
        is Some(node) &&
        @lower.node_input_target(node, 0) is Some(input_target) &&
        @lower.preparation_carrier_at(
          @lower.bound_preparation(owner),
          input_target,
        )
        is Some(input_carrier) &&
        @carrier.kind(input_carrier) == @carrier.RelationKind
      let relations : Array[@execution.ProducerRead] = []
      let mut carrier_input = None
      for input in inputs {
        match input {
          @local.RelationInput(value) => relations.push(value)
          @local.SuppliedRelationInput(_) =>
            return Err(@connector.Execution(@execution.InputSet))
          @local.CarrierInput(value) =>
            if carrier_input is Some(_) {
              return Err(@connector.InvalidLimits)
            } else {
              carrier_input = Some(value)
            }
        }
      }
      if direct_relation {
        if relations.length() != 1 || carrier_input is Some(_) {
          return Err(@connector.InvalidLimits)
        }
      } else if direct_session ||
        direct_watermark ||
        direct_dedupe ||
        direct_window ||
        direct_projection {
        if relations.length() != 0 || carrier_input is None {
          return Err(@connector.InvalidLimits)
        }
      } else if direct_rows {
        if relations.length() != 1 || carrier_input is Some(_) {
          return Err(@connector.InvalidLimits)
        }
      } else if relations.length() != inputs.length() ||
        carrier_input is Some(_) {
        return Err(@connector.InvalidLimits)
      }
      let state : Execution = {
        generated: sequence,
        sequence: @execution.generated_prepared_sequence(sequence),
        inputs: relations,
        carrier_input,
        relation_output: direct_relation,
        row_step: if direct_rows {
          first_step
        } else {
          0
        },
        event_step: if direct_session ||
          direct_watermark ||
          direct_dedupe ||
          direct_window {
          first_step
        } else {
          1
        },
        projection_step: if direct_projection {
          Some(first_step)
        } else if direct_session ||
          direct_watermark ||
          direct_dedupe ||
          direct_window {
          None
        } else if step_count == 3 {
          Some(2)
        } else {
          None
        },
        control: @bounded.control(),
        limits,
        storage_bytes,
        max_rows,
        max_value_bytes,
        phase: if direct_projection {
          StartProjection
        } else if direct_session ||
          direct_watermark ||
          direct_dedupe ||
          direct_window {
          StartWatermark
        } else {
          StartRows
        },
        rows: None,
        row_events: None,
        watermark: None,
        dedupe: None,
        window: None,
        session: None,
        watermarked: None,
        projection: None,
        progress: @bounded.stage_progress(),
        reclaimed: false,
      }
      Ok(
        @local.managed_provider_execution(
          quantum => advance_execution(state, quantum),
          fn() { @bounded.request_cancel(state.control) },
          fn() { state.phase is Terminal },
          fn() { cleanup_execution(state) },
        ),
      )
    },
    bounded_relation_capacity=if bounded_constructor {
      Some((sequence, execution, measurement, _) => {
        guard @execution.generated_bounded_events_projection_capacity(
            sequence, execution, measurement,
          )
          is Some(base) &&
          events_projection_record_workspace(limits, storage_bytes)
          is Some(records) &&
          @execution.checked_preparation_add_product(
            base.execution_bytes,
            records,
            1L,
          )
          is Some(total) else {
          return None
        }
        @execution.execution_capacity(
          base.retained_bytes,
          Int64::max(base.retained_bytes, total),
        )
      })
    } else {
      None
    },
  )
}

///|
// Record fields/indexes and checked flat values are independent of the two
// storage byte quotas. Keep both generations and both append workspaces,
// plus the two identity streams and their drained bounded fragments. Each
// completed stage clears its append/field cursor before the next stage starts;
// the retained session does not add a third active append workspace.
fn events_projection_record_workspace(
  limits : @storage.Limits,
  storage_bytes : Int64,
) -> Int64? {
  guard storage_bytes >= 0L &&
    limits.max_input_records >= 0 &&
    limits.max_records >= 0 &&
    limits.max_fields_per_record >= 0 &&
    limits.max_value_nodes >= 0 &&
    limits.max_total_value_bytes >= 0 &&
    limits.max_retained_value_bytes >= 0 &&
    limits.max_workspace_slots >= 0 &&
    limits.max_value_depth >= 0 else {
    return None
  }
  // Both generations retain width + 2 slots per accepted record. Only
  // one append per generation can hold the borrowed fields, key comparison
  // and emitter stacks. A caller may impose a tighter total slot ceiling.
  let width = limits.max_fields_per_record
  guard @storage.append_workspace_slots(width, 1, limits.max_value_depth)
    is Some(append) &&
    @storage.append_workspace_slots(0, 1, limits.max_value_depth)
    is Some(compare) else {
    return None
  }
  let slots = limits.max_workspace_slots.to_int64()
  let rows = Int32::min(limits.max_records, limits.max_input_records).to_int64()
  let cells = Int64::min(slots, rows * width.to_int64())
  let scratch = append.to_int64() + compare.to_int64() + width.to_int64() + 2L
  let workspace = Int64::min(slots, cells + 2L * rows + scratch)
  @execution.execution_capacity_inventory_bytes([
    { unit: QuotedBytes, count: storage_bytes, copies: 2, },
    {
      unit: CursorRootSlots,
      count: limits.max_input_records.to_int64(),
      copies: 2,
    },
    { unit: CursorRootSlots, count: cells, copies: 2, },
    // The storage byte counter measures identity DATA, not the fixed digest
    // String used by the private collision index (two 71-unit generations).
    {
      unit: CanonicalWireBytes,
      count: limits.max_records.to_int64(),
      copies: 142,
    },
    {
      unit: ValueNodeSlots,
      count: Int64::max(cells, limits.max_value_nodes.to_int64()),
      copies: 2,
    },
    {
      unit: DecodedTextBytes,
      count: Int32::max(
        limits.max_total_value_bytes,
        limits.max_retained_value_bytes,
      ).to_int64(),
      copies: 2,
    },
    { unit: CursorRootSlots, count: workspace, copies: 2, },
    { unit: CanonicalWireBytes, count: 512L, copies: 4, },
  ])
}
