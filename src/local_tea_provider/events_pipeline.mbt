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
priv enum EventsTask {
  BuildEvents
  LabelWatermark
  DeduplicateEvents
  WindowEvents
  SessionEvents
  SessionRows
  ExportEvents
}

///|
priv struct Execution {
  generated : @execution.GeneratedSequence
  sequence : @lower.PreparedSequence
  inputs : Array[@execution.ProducerRead]
  carrier_input : @lifecycle.ProducerView?
  task : EventsTask
  step : Int32
  control : @bounded.Control
  limits : @storage.Limits
  storage_bytes : Int64
  max_rows : Int32
  max_value_bytes : Int32
  mut phase : Phase
  mut rows : @bridge.RowsToEventsExecution?
  mut watermark : @tea.WatermarkExecution?
  mut dedupe : @tea.DedupeExecution?
  mut window : @tea.EventWindowExecution?
  mut session : @tea.SessionExecution?
  mut projection : @bridge.EventsToRowsExecution?
  mut stage_progress : Int64
  mut stage_work : Int64
  mut terminal : Bool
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
  value.terminal = true
  value.phase = Terminal
  Ok(@local.managed_provider_failed(issue(), 0L, 0L))
}

///|
fn checked_events_task(
  sequence : @execution.GeneratedSequence,
) -> (Int32, EventsTask)? {
  let prepared = @lower.bound_preparation(
    @execution.generated_sequence_owner(sequence),
  )
  guard @execution.generated_sequence_step_count(sequence) == 1 &&
    @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) &&
    @lower.node_at(prepared, step) is Some(node) else {
    return None
  }
  let placement = @lower.node_managed_operation(node).placement
  let task = match @lower.payload(node) {
    @lower.EventValue(event) =>
      match @event.options(event) {
        @event.ToEvents if placement is CarrierOperation => BuildEvents
        @event.Watermark(_, _) if placement is CarrierOperation =>
          LabelWatermark
        @event.Dedupe(_) if placement is CarrierOperation => DeduplicateEvents
        @event.Session(_) =>
          match placement {
            CarrierOperation => SessionEvents
            FamilyRelationInterval => SessionRows
            _ => return None
          }
        _ => return None
      }
    @lower.RowWindow(_) if placement is CarrierOperation &&
      @carrier.kind(@lower.node_output_carrier(node)) is EventsKind =>
      WindowEvents
    @lower.CarrierProjection(projection) if placement is CarrierOperation &&
      @carrier_projection.operation(projection) is Events => ExportEvents
    _ => return None
  }
  Some((step, task))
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
fn delta(current : Int64, prior : Int64) -> Int64? {
  if current < prior {
    None
  } else {
    Some(current - prior)
  }
}

///|
fn reset_stage(value : Execution) -> Unit {
  value.stage_progress = 0L
  value.stage_work = 0L
}

///|
fn continue_poll(
  value : Execution,
  progress : Int64,
  work : Int64,
) -> @local.ManagedProviderPoll? {
  guard delta(progress, value.stage_progress) is Some(progress_delta) &&
    delta(work, value.stage_work) is Some(work_delta) else {
    return None
  }
  value.stage_progress = progress
  value.stage_work = work
  Some(@local.managed_provider_continue(progress_delta, work_delta))
}

///|
fn terminal_poll(
  value : Execution,
  progress : Int64,
  work : Int64,
  stopped : Bool,
  failure~ : @connector.FixedComputeIssue = issue(),
) -> @local.ManagedProviderPoll? {
  guard delta(progress, value.stage_progress) is Some(progress_delta) &&
    delta(work, value.stage_work) is Some(work_delta) else {
    return None
  }
  value.terminal = true
  value.phase = Terminal
  if stopped {
    Some(@local.managed_provider_stopped_poll(progress_delta, work_delta))
  } else {
    Some(@local.managed_provider_failed(failure, progress_delta, work_delta))
  }
}

///|
fn complete_events(
  value : Execution,
  output : @records.Completed,
  progress : Int64,
  work : Int64,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  guard delta(progress, value.stage_progress) is Some(progress_delta) &&
    delta(work, value.stage_work) is Some(work_delta) else {
    @records.discard_completed(output) |> ignore
    return fail_execution(value)
  }
  let material = match @records.completed_material(output) {
    Ok(material) => material
    Err(_) => {
      @records.discard_completed(output) |> ignore
      return fail_execution(value)
    }
  }
  value.terminal = true
  value.phase = Terminal
  Ok(
    @local.managed_provider_carrier_complete(
      material, progress_delta, work_delta,
    ),
  )
}

///|
fn advance_execution(
  value : Execution,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  if quantum <= 0 || value.terminal {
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
            value.step,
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
        reset_stage(value)
      }
      Rows => {
        guard value.rows is Some(active) else { return fail_execution(value) }
        match @bridge.advance_rows_to_events(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) =>
            return complete_events(value, output, progress, work)
          Ok(@bridge.Failed(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Stopped(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, true) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
        }
      }
      StartWatermark => {
        match value.task {
          LabelWatermark => {
            guard value.carrier_input is Some(view) else {
              return fail_execution(value)
            }
            match
              @tea.start_watermark_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => value.watermark = Some(execution)
              Err(_) => return fail_execution(value)
            }
          }
          DeduplicateEvents => {
            guard value.carrier_input is Some(view) else {
              return fail_execution(value)
            }
            match
              @tea.start_dedupe_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => value.dedupe = Some(execution)
              Err(_) => return fail_execution(value)
            }
          }
          SessionEvents | SessionRows => {
            let started = match value.carrier_input {
              Some(view) =>
                @tea.start_session_view(
                  value.control,
                  value.sequence,
                  value.step,
                  view,
                  value.limits,
                  value.storage_bytes,
                  fn() { true },
                )
              None =>
                @tea.start_session_relation(
                  value.control,
                  value.sequence,
                  value.step,
                  value.inputs[0],
                  value.limits,
                  value.storage_bytes,
                  fn() { true },
                  output_record_limit=@execution.generated_session_output_ceiling(
                    value.generated,
                    value.step,
                  ),
                )
            }
            match started {
              Ok(execution) => value.session = Some(execution)
              Err(_) => return fail_execution(value)
            }
          }
          WindowEvents => {
            guard value.carrier_input is Some(view) else {
              return fail_execution(value)
            }
            match
              @tea.start_event_window_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => value.window = Some(execution)
              Err(_) => return fail_execution(value)
            }
          }
          _ => return fail_execution(value)
        }
        value.phase = Watermark
        reset_stage(value)
      }
      Watermark =>
        if value.watermark is Some(active) {
          match @tea.advance_watermark(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.Continue(progress~, work~)) => {
              guard continue_poll(value, progress, work) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.Complete(output, progress~, work~)) =>
              return complete_events(value, output, progress, work)
            Ok(@tea.Failed(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, false) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.Stopped(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, true) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
          }
        } else if value.dedupe is Some(active) {
          match @tea.advance_dedupe(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.DedupeContinue(progress~, work~)) => {
              guard continue_poll(value, progress, work) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.DedupeComplete(output, progress~, work~)) =>
              return complete_events(value, output, progress, work)
            Ok(@tea.DedupeFailed(failure, progress~, work~)) => {
              let failure = match failure {
                @tea.DedupeTopTie(leader, candidate) =>
                  @connector.Execution(
                    @execution.Rows(value.step, DedupeTopTie(leader, candidate)),
                  )
                _ => issue()
              }
              guard terminal_poll(value, progress, work, false, failure~)
                is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.DedupeStopped(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, true) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
          }
        } else if value.window is Some(active) {
          match @tea.advance_event_window(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.EventWindowContinue(progress~, work~)) => {
              guard continue_poll(value, progress, work) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.EventWindowComplete(output, progress~, work~)) =>
              return complete_events(value, output, progress, work)
            Ok(@tea.EventWindowFailed(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, false) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.EventWindowStopped(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, true) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
          }
        } else if value.session is Some(active) {
          match @tea.advance_session(active, quantum) {
            Err(_) => return fail_execution(value)
            Ok(@tea.SessionContinue(progress~, work~)) => {
              guard continue_poll(value, progress, work) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
            Ok(@tea.SessionComplete(output, progress~, work~)) => {
              guard delta(progress, value.stage_progress)
                is Some(progress_delta) &&
                delta(work, value.stage_work) is Some(work_delta) else {
                return fail_execution(value)
              }
              if value.task is SessionRows {
                let started = match
                  @bridge.start_completed_relation_to_rows(
                    value.control,
                    @execution.generated_completion_preparation(value.generated),
                    value.sequence,
                    value.step,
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
                reset_stage(value)
                // The projection now owns the completed Relation records.
                // Do not replace this handoff with the Events Bridge phase,
                // including when completion itself reported no new work.
                return Ok(
                  @local.managed_provider_continue(progress_delta, work_delta),
                )
              }
              return complete_events(value, output, progress, work)
            }
            Ok(@tea.SessionFailed(failure, progress~, work~)) => {
              guard terminal_poll(value, progress, work, false) is Some(poll) else {
                return fail_execution(value)
              }
              if failure
                is @tea.SessionOutput(@records.Storage(@storage.RecordLimit)) &&
                poll is @local.Failed(_, progress~, work~) {
                return Ok(
                  @local.managed_provider_failed(
                    @connector.Execution(@execution.Rows(value.step, RowLimit)),
                    progress,
                    work,
                  ),
                )
              }
              return Ok(poll)
            }
            Ok(@tea.SessionStopped(_, progress~, work~)) => {
              guard terminal_poll(value, progress, work, true) is Some(poll) else {
                return fail_execution(value)
              }
              return Ok(poll)
            }
          }
        } else {
          return fail_execution(value)
        }
      StartProjection => {
        guard value.carrier_input is Some(view) else {
          return fail_execution(value)
        }
        let started = match
          @bridge.start_events_view_to_rows(
            value.control,
            @execution.generated_completion_preparation(value.generated),
            value.sequence,
            value.step,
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
        value.projection = Some(started)
        value.phase = Projection
        reset_stage(value)
      }
      Projection => {
        guard value.projection is Some(active) else {
          return fail_execution(value)
        }
        match @bridge.advance_events_to_rows(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) => {
            guard delta(progress, value.stage_progress) is Some(progress_delta) &&
              delta(work, value.stage_work) is Some(work_delta) else {
              return fail_execution(value)
            }
            value.terminal = true
            value.phase = Terminal
            return Ok(
              @local.managed_provider_complete(
                output, progress_delta, work_delta,
              ),
            )
          }
          Ok(@bridge.Failed(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Stopped(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, true) is Some(poll) else {
              return fail_execution(value)
            }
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
  if !value.terminal {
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
  let construct = if bounded_constructor {
    fn(accepts, capacity, start) {
      @local.managed_provider_with_priced_relation_inputs(
        accepts,
        capacity,
        start,
        (sequence, execution, measurement, _) => {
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
        },
      )
    }
  } else {
    @local.managed_provider_with_inputs
  }
  construct(
    sequence => checked_events_task(sequence) is Some(_),
    fn(sequence) {
      if checked_events_task(sequence) is Some(_) {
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
      guard storage_bytes >= 0L &&
        checked_events_task(sequence) is Some((step, task)) else {
        return Err(@connector.InvalidLimits)
      }
      let (relations, carrier_input) = match (task, inputs) {
        (BuildEvents | SessionRows, [@local.RelationInput(read)]) =>
          ([read], None)
        (
          LabelWatermark
          | DeduplicateEvents
          | WindowEvents
          | SessionEvents
          | ExportEvents,
          [@local.CarrierInput(view)],
        ) => ([], Some(view))
        _ =>
          if inputs.any(input => input is @local.SuppliedRelationInput(_)) {
            return Err(@connector.Execution(@execution.InputSet))
          } else {
            return Err(@connector.InvalidLimits)
          }
      }
      let state : Execution = {
        generated: sequence,
        sequence: @execution.generated_prepared_sequence(sequence),
        inputs: relations,
        carrier_input,
        task,
        step,
        control: @bounded.control(),
        limits,
        storage_bytes,
        max_rows,
        max_value_bytes,
        phase: match task {
          BuildEvents => StartRows
          ExportEvents => StartProjection
          _ => StartWatermark
        },
        rows: None,
        watermark: None,
        dedupe: None,
        window: None,
        session: None,
        projection: None,
        stage_progress: 0L,
        stage_work: 0L,
        terminal: false,
        reclaimed: false,
      }
      Ok(
        @local.managed_provider_execution(
          quantum => advance_execution(state, quantum),
          fn() { @bounded.request_cancel(state.control) },
          fn() { state.terminal },
          fn() { cleanup_execution(state) },
        ),
      )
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
