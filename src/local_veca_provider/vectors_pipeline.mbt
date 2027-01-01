///|
priv enum Phase {
  StartBindingRows
  BindingRows
  StartRows
  Rows
  StartKernel
  Kernel
  StartProjection
  Projection
  StartNearest
  Nearest
  StartRanking
  Ranking
  Terminal
}

///|
priv enum VectorExecution {
  Normalize(@veca.NormalizeExecution)
  Score(@veca.ScoreExecution)
  Pool(@veca.PoolExecution)
}

///|
priv enum VectorsTask {
  BuildVectors
  NormalizeVectors
  ScoreVectors
  PoolCarrierVectors
  PoolRelationVectors
  ProjectVectors
  CompareNearest
  MergeRankings
  BindVectorRows
}

///|
priv struct Execution {
  generated : @execution.GeneratedSequence
  sequence : @lower.PreparedSequence
  task : VectorsTask
  step : Int32
  inputs : Array[@local.ManagedProviderInput]
  relation_inputs : Array[@execution.ProducerRead]?
  carrier_input : @lifecycle.ProducerView?
  ranking_inputs : Array[@veca.RankingInput]?
  control : @bounded.Control
  limits : @storage.Limits
  storage_bytes : Int64
  max_rows : Int32
  max_value_bytes : Int32
  execution_limits : @execution.SequenceExecutionLimits
  mut phase : Phase
  mut binding_execution : @execution.BoundedBindingRowsExecution?
  mut rows : @bridge.RowsToVectorsExecution?
  mut kernel : VectorExecution?
  mut projection : @bridge.VectorsToRowsExecution?
  mut nearest : @veca.NearestExecution?
  mut ranking : @veca.RankingExecution?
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
fn checked_vectors_task(
  sequence : @execution.GeneratedSequence,
) -> (Int32, VectorsTask)? {
  let prepared = @lower.bound_preparation(
    @execution.generated_sequence_owner(sequence),
  )
  guard @execution.generated_sequence_step_count(sequence) == 1 &&
    @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) &&
    @execution.generated_sequence_step_at(sequence, 0) is Some(kernel) &&
    @lower.node_at(prepared, step) is Some(node) else {
    return None
  }
  let placement = @lower.node_managed_operation(node).placement
  let task = match @lower.payload(node) {
    @lower.VectorValue(vector) if placement is CarrierOperation =>
      match @vector.operation(vector) {
        @vector.ToVectors => BuildVectors
        @vector.NormalizeVectors => NormalizeVectors
        @vector.ScoreVectors => ScoreVectors
      }
    @lower.CarrierProjection(projection) if placement is CarrierOperation &&
      @carrier_projection.operation(projection) is Vectors => ProjectVectors
    @lower.PoolValue(_) if placement is CarrierOperation =>
      match
        @lower.node_input_target(node, 0)
        .bind(target => @lower.preparation_carrier_at(prepared, target))
        .map(@carrier.kind) {
        Some(RelationKind) => PoolRelationVectors
        Some(VectorsKind) => PoolCarrierVectors
        _ => return None
      }
    @lower.NearestValue(_) => CompareNearest
    @lower.RankingValue(_) if placement is FamilyRelationInterval =>
      MergeRankings
    _ if kernel is @lower.RowStep(binding) &&
      @lower.kernel_has_veca_bindings(binding) => BindVectorRows
    _ => return None
  }
  Some((step, task))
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
fn relation_inputs(
  inputs : Array[@local.ManagedProviderInput],
) -> Array[@execution.ProducerRead]? {
  let relations = []
  for input in inputs {
    match input {
      @local.RelationInput(read) => relations.push(read)
      @local.SuppliedRelationInput(_) | @local.CarrierInput(_) => return None
    }
  }
  Some(relations)
}

///|
fn ranking_inputs(
  inputs : Array[@local.ManagedProviderInput],
) -> Array[@veca.RankingInput]? {
  let relations = []
  for input in inputs {
    match input {
      @local.RelationInput(read) =>
        relations.push(@veca.ranking_producer_input(read))
      @local.SuppliedRelationInput(read) =>
        relations.push(@veca.ranking_supplied_input(read))
      @local.CarrierInput(_) => return None
    }
  }
  Some(relations)
}

///|
fn nearest_input(
  input : @local.ManagedProviderInput,
) -> @veca.NearestProducerInput? {
  match input {
    @local.RelationInput(read) => Some(@veca.nearest_relation_producer(read))
    @local.SuppliedRelationInput(_) => None
    @local.CarrierInput(view) => Some(@veca.nearest_carrier_producer(view))
  }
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
    Some(@local.managed_provider_failed(issue(), progress_delta, work_delta))
  }
}

///|
fn complete_vectors(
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
fn cleanup_kernel_execution(
  value : VectorExecution,
) -> Result[Bool, @connector.FixedComputeIssue] {
  match value {
    Normalize(execution) =>
      @veca.cleanup_normalize(execution).map_err(_ => issue())
    Score(execution) => @veca.cleanup_score(execution).map_err(_ => issue())
    Pool(execution) => @veca.cleanup_pool(execution).map_err(_ => issue())
  }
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
      StartBindingRows => {
        guard value.relation_inputs is Some(inputs) && inputs.length() == 1 else {
          return fail_execution(value)
        }
        let started = match
          @execution.start_bounded_binding_rows(
            value.control,
            value.generated,
            @execution.trusted_output_relation_input(inputs[0]),
            value.max_rows,
            value.execution_limits.rows.input_values,
            value.execution_limits.rows.output_values,
            value.execution_limits.max_work,
            value.execution_limits.max_frames,
            value.execution_limits.rows.operation_entries,
            value.max_value_bytes,
          ) {
          Ok(execution) => execution
          Err(_) => return fail_execution(value)
        }
        value.binding_execution = Some(started)
        value.phase = BindingRows
        reset_stage(value)
      }
      BindingRows => {
        guard value.binding_execution is Some(active) else {
          return fail_execution(value)
        }
        match @execution.advance_bounded_binding_rows(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@execution.BoundedBindingRowsContinue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@execution.BoundedBindingRowsComplete(output, progress~, work~)) => {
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
          Ok(@execution.BoundedBindingRowsFailed(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@execution.BoundedBindingRowsStopped(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, true) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
        }
      }
      StartRows => {
        guard value.relation_inputs is Some(inputs) && inputs.length() == 1 else {
          return fail_execution(value)
        }
        if value.task is PoolRelationVectors {
          let started = match
            @veca.start_relation_pool(
              value.control,
              value.sequence,
              value.step,
              inputs[0],
              value.limits,
              value.storage_bytes,
              fn() { true },
            ) {
            Ok(execution) => execution
            Err(_) => return fail_execution(value)
          }
          value.kernel = Some(Pool(started))
          value.phase = Kernel
          reset_stage(value)
          continue
        }
        let started = match
          @bridge.start_rows_to_vectors(
            value.control,
            value.sequence,
            value.step,
            inputs[0],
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
        match @bridge.advance_rows_to_vectors(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) =>
            return complete_vectors(value, output, progress, work)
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
      StartKernel => {
        guard value.carrier_input is Some(view) else {
          return fail_execution(value)
        }
        let started = match value.task {
          NormalizeVectors =>
            match
              @veca.start_normalize_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => Normalize(execution)
              Err(_) => return fail_execution(value)
            }
          ScoreVectors =>
            match
              @veca.start_score_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => Score(execution)
              Err(_) => return fail_execution(value)
            }
          PoolCarrierVectors =>
            match
              @veca.start_pool_view(
                value.control,
                value.sequence,
                value.step,
                view,
                value.limits,
                value.storage_bytes,
                fn() { true },
              ) {
              Ok(execution) => Pool(execution)
              Err(_) => return fail_execution(value)
            }
          _ => return fail_execution(value)
        }
        value.kernel = Some(started)
        value.phase = Kernel
        reset_stage(value)
      }
      Kernel => {
        guard value.kernel is Some(active) else { return fail_execution(value) }
        let poll = match active {
          Normalize(execution) =>
            match @veca.advance_normalize(execution, quantum) {
              Ok(@veca.Continue(progress~, work~)) =>
                Some((0, None, progress, work))
              Ok(@veca.Complete(output, progress~, work~)) =>
                Some((1, Some(output), progress, work))
              Ok(@veca.Failed(_, progress~, work~)) =>
                Some((2, None, progress, work))
              Ok(@veca.Stopped(_, progress~, work~)) =>
                Some((3, None, progress, work))
              Err(_) => None
            }
          Score(execution) =>
            match @veca.advance_score(execution, quantum) {
              Ok(@veca.ScoreContinue(progress~, work~)) =>
                Some((0, None, progress, work))
              Ok(@veca.ScoreComplete(output, progress~, work~)) =>
                Some((1, Some(output), progress, work))
              Ok(@veca.ScoreFailed(_, progress~, work~)) =>
                Some((2, None, progress, work))
              Ok(@veca.ScoreStopped(_, progress~, work~)) =>
                Some((3, None, progress, work))
              Err(_) => None
            }
          Pool(execution) =>
            match @veca.advance_pool(execution, quantum) {
              Ok(@veca.PoolContinue(progress~, work~)) =>
                Some((0, None, progress, work))
              Ok(@veca.PoolComplete(output, progress~, work~)) =>
                Some((1, Some(output), progress, work))
              Ok(@veca.PoolFailed(_, progress~, work~)) =>
                Some((2, None, progress, work))
              Ok(@veca.PoolStopped(_, progress~, work~)) =>
                Some((3, None, progress, work))
              Err(_) => None
            }
        }
        guard poll is Some((kind, output, progress, work)) else {
          return fail_execution(value)
        }
        match kind {
          0 => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          1 => {
            guard output is Some(completed) else {
              return fail_execution(value)
            }
            return complete_vectors(value, completed, progress, work)
          }
          2 => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          3 => {
            guard terminal_poll(value, progress, work, true) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          _ => return fail_execution(value)
        }
      }
      StartProjection => {
        let limits : @execution.ValueLimits = {
          max_nodes: value.limits.max_value_nodes,
          max_text_bytes: value.max_value_bytes,
          max_depth: value.limits.max_value_depth,
          max_work: value.limits.max_work,
        }
        guard value.carrier_input is Some(view) else {
          return fail_execution(value)
        }
        let started_result = @bridge.start_vectors_view_to_rows(
          value.control,
          @execution.generated_completion_preparation(value.generated),
          value.sequence,
          value.step,
          view,
          value.max_rows,
          limits,
          value.limits.max_workspace_slots,
          value.max_value_bytes,
          control_work_limit=Some(value.limits.max_work),
        )
        let started = match started_result {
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
        match @bridge.advance_vectors_to_rows(active, quantum) {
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
      StartNearest => {
        let prepared = @execution.generated_prepared_sequence(value.generated)
        let selected = @execution.completion_preparation_selected_step(
            @execution.generated_completion_preparation(value.generated),
          )
          is Some(_)
        guard @lower.sequence_step(prepared, value.step)
          is Some(@lower.VectorStep(_)) else {
          return fail_execution(value)
        }
        guard @lower.node_at(
            @lower.bound_preparation(
              @execution.generated_sequence_owner(value.generated),
            ),
            value.step,
          )
          is Some(nearest_node) else {
          return fail_execution(value)
        }
        let nearest_inputs = []
        for side in 0..<2 {
          let input_index = if selected {
            @lower.node_input_target(nearest_node, side).map(_ => side)
          } else {
            match @lower.node_input_target(nearest_node, side) {
              Some(@pipeline.Input(index)) => Some(index)
              _ => None
            }
          }
          guard input_index is Some(index) &&
            value.inputs.get(index) is Some(input) &&
            nearest_input(input) is Some(prepared_input) else {
            return fail_execution(value)
          }
          nearest_inputs.push(prepared_input)
        }
        let left = nearest_inputs[0]
        let right = nearest_inputs[1]
        let started_result = if value.relation_inputs is Some(_) {
          match value.relation_inputs {
            Some(inputs) =>
              @veca.start_nearest_inputs_with_relations(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.step,
                left,
                right,
                value.max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.limits.max_workspace_slots,
                value.max_value_bytes,
                inputs,
              )
            None => Err(@veca.InvalidNearestKernel)
          }
        } else {
          @veca.start_nearest_inputs(
            value.control,
            @execution.generated_completion_preparation(value.generated),
            value.sequence,
            value.step,
            left,
            right,
            value.max_rows,
            {
              max_nodes: value.limits.max_value_nodes,
              max_text_bytes: value.max_value_bytes,
              max_depth: value.limits.max_value_depth,
              max_work: value.limits.max_work,
            },
            value.limits.max_workspace_slots,
            value.limits.max_workspace_slots,
            value.max_value_bytes,
          )
        }
        let started = match started_result {
          Ok(execution) => execution
          Err(_) => return fail_execution(value)
        }
        value.nearest = Some(started)
        value.phase = Nearest
        reset_stage(value)
      }
      Nearest => {
        guard value.nearest is Some(active) else {
          return fail_execution(value)
        }
        match @veca.advance_nearest(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@veca.NearestContinue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@veca.NearestComplete(output, progress~, work~)) => {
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
          Ok(@veca.NearestFailed(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@veca.NearestStopped(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, true) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
        }
      }
      StartRanking => {
        guard value.ranking_inputs is Some(inputs) else {
          return fail_execution(value)
        }
        let started = match
          @veca.start_ranking_inputs(
            value.control,
            @execution.generated_completion_preparation(value.generated),
            value.sequence,
            value.step,
            inputs,
            value.max_rows,
            {
              max_nodes: value.limits.max_value_nodes,
              max_text_bytes: value.max_value_bytes,
              max_depth: value.limits.max_value_depth,
              max_work: value.limits.max_work,
            },
            value.limits.max_workspace_slots,
            value.limits.max_workspace_slots,
            value.max_value_bytes,
            control_work_limit=Some(value.limits.max_work),
          ) {
          Ok(execution) => execution
          Err(_) => return fail_execution(value)
        }
        value.ranking = Some(started)
        value.phase = Ranking
        reset_stage(value)
      }
      Ranking => {
        guard value.ranking is Some(active) else {
          return fail_execution(value)
        }
        match @veca.advance_ranking(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@veca.RankingContinue(progress~, work~)) => {
            guard continue_poll(value, progress, work) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@veca.RankingComplete(output, progress~, work~)) => {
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
          Ok(@veca.RankingFailed(_, progress~, work~)) => {
            guard terminal_poll(value, progress, work, false) is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@veca.RankingStopped(_, progress~, work~)) => {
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
    match @bridge.cleanup_rows_to_vectors(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.binding_execution is Some(active) {
    match @execution.cleanup_bounded_binding_rows(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.kernel is Some(active) {
    match cleanup_kernel_execution(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.projection is Some(active) {
    match @bridge.cleanup_vectors_to_rows(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.nearest is Some(active) {
    match @veca.cleanup_nearest(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.ranking is Some(active) {
    match @veca.cleanup_ranking(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  let rows_pending = match value.rows {
    Some(active) => @bridge.rows_to_vectors_cleanup_pending(active)
    None => false
  }
  let binding_pending = match value.binding_execution {
    Some(active) => @execution.bounded_binding_rows_cleanup_pending(active)
    None => false
  }
  let kernel_pending = match value.kernel {
    Some(Normalize(active)) => @veca.normalize_cleanup_pending(active)
    Some(Score(active)) => @veca.score_cleanup_pending(active)
    Some(Pool(active)) => @veca.pool_cleanup_pending(active)
    None => false
  }
  let projection_pending = match value.projection {
    Some(active) => @bridge.vectors_to_rows_cleanup_pending(active)
    None => false
  }
  let nearest_pending = match value.nearest {
    Some(active) => @veca.nearest_cleanup_pending(active)
    None => false
  }
  let ranking_pending = match value.ranking {
    Some(active) => @veca.ranking_cleanup_pending(active)
    None => false
  }
  if failed {
    return Err(issue())
  }
  if binding_pending ||
    rows_pending ||
    kernel_pending ||
    projection_pending ||
    nearest_pending ||
    ranking_pending {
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
  let max_workspace_slots = limits.max_workspace_slots
  let construct = if bounded_constructor {
    fn(accepts, capacity, start) {
      @local.managed_provider_with_priced_relation_inputs(
        accepts,
        capacity,
        start,
        (sequence, execution, measurement, received_rows) => {
          // Count every authored occurrence, including repeated input ports.
          // Their count also bounds the number of distinct physical ports.
          let workspace = received_rows
            .bind(rows => {
              guard @execution.generated_sequence_step_at(sequence, 0)
                is Some(@lower.VectorStep(prepared)) &&
                @lower.vector_ranking_input_count(prepared) is Some(inputs) &&
                @lower.vector_ranking_by_count(prepared) is Some(by) else {
                return None
              }
              @veca.ranking_workspace(
                rows,
                by,
                @lower.vector_ranking_tie_break_count(prepared).unwrap_or(0),
                inputs,
                inputs,
                max_value_depth=limits.max_value_depth,
              )
            })
            .unwrap_or(max_workspace_slots)
          @execution.generated_bounded_ranking_capacity(
            sequence,
            execution,
            measurement,
            Int32::min(max_workspace_slots, workspace),
          )
        },
      )
    }
  } else {
    @local.managed_provider_with_inputs
  }
  construct(
    sequence => checked_vectors_task(sequence) is Some(_),
    sequence => {
      if checked_vectors_task(sequence) is Some(_) {
        Some(capacity)
      } else {
        None
      }
    },
    fn(sequence, inputs, max_rows, max_value_bytes, execution_limits) {
      let limits = {
        ..limits,
        max_work: Int32::min(limits.max_work, execution_limits.max_work),
      }
      guard storage_bytes >= 0L &&
        checked_vectors_task(sequence) is Some((step, task)) else {
        return Err(@connector.InvalidLimits)
      }
      let relations = relation_inputs(inputs)
      let rankings = ranking_inputs(inputs)
      let carrier_input = match (task, inputs) {
        (
          ProjectVectors
          | NormalizeVectors
          | ScoreVectors
          | PoolCarrierVectors,
          [@local.CarrierInput(view)],
        ) => Some(view)
        (
          ProjectVectors
          | NormalizeVectors
          | ScoreVectors
          | PoolCarrierVectors,
          _,
        ) => return Err(@connector.Execution(@execution.InputSet))
        (MergeRankings, _) if rankings is None =>
          return Err(@connector.Execution(@execution.InputSet))
        (BuildVectors | PoolRelationVectors | BindVectorRows, _) if relations
          is None => return Err(@connector.Execution(@execution.InputSet))
        _ => None
      }
      let state : Execution = {
        generated: sequence,
        sequence: @execution.generated_prepared_sequence(sequence),
        inputs: inputs.copy(),
        relation_inputs: relations,
        carrier_input,
        task,
        step,
        ranking_inputs: rankings,
        control: @bounded.control(),
        limits,
        storage_bytes,
        max_rows,
        max_value_bytes,
        execution_limits,
        phase: match task {
          ProjectVectors => StartProjection
          NormalizeVectors | ScoreVectors | PoolCarrierVectors => StartKernel
          BindVectorRows => StartBindingRows
          CompareNearest => StartNearest
          MergeRankings => StartRanking
          BuildVectors | PoolRelationVectors => StartRows
        },
        rows: None,
        binding_execution: None,
        kernel: None,
        projection: None,
        nearest: None,
        ranking: None,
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
