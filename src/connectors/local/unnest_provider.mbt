///|
fn bounded_unnest_issue(
  issue : @execution.BoundedUnnestIssue,
  step : Int32,
) -> @connector.FixedComputeIssue {
  match issue {
    @execution.InputLimit => @connector.Execution(@execution.InputLimit)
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
fn unnest_provider(
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> ManagedProvider {
  managed_provider_with_inputs(
    sequence => {
      guard @execution.generated_sequence_step_index_at(sequence, 0)
        is Some(step) &&
        @execution.generated_sequence_step_index_at(sequence, 1) is None &&
        @execution.generated_sequence_step_at(sequence, 0)
        is Some(@lower.RowStep(kernel)) &&
        @lower.kernel_unnest(kernel) is Some(_) else {
        return false
      }
      @lower.node_at(
        @lower.bound_preparation(@execution.generated_sequence_owner(sequence)),
        step,
      )
      .map(node => @lower.node_accepts_managed_relation_view(node, 0))
      .unwrap_or(false)
    },
    sequence => {
      @execution.generated_bounded_sequence_capacity(
        sequence, limits, measurement,
      )
    },
    (sequence, inputs, _max_rows, max_value_bytes, execution) => {
      guard inputs is [input] &&
        @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      let control = @bounded.control()
      let started = match input {
        RelationInput(read) =>
          @execution.start_bounded_unnest(
            control,
            sequence,
            read,
            execution.rows.max_rows,
            execution.rows.input_values,
            execution.rows.output_values,
            execution.max_work,
            execution.max_frames,
            execution.rows.operation_entries,
            max_value_bytes,
          )
        SuppliedRelationInput(read) =>
          @execution.start_bounded_unnest_supplied(
            control,
            sequence,
            read,
            execution.rows.max_rows,
            execution.rows.input_values,
            execution.rows.output_values,
            execution.max_work,
            execution.max_frames,
            execution.rows.operation_entries,
            max_value_bytes,
          )
        CarrierInput(_) => return Err(@connector.Execution(@execution.InputSet))
      }
      let active = match started {
        Ok(value) => value
        Err(issue) => return Err(bounded_unnest_issue(issue, step))
      }
      Ok(
        bounded_session_execution(
          quantum => {
            match @execution.advance_bounded_unnest(active, quantum) {
              Err(issue) => Err(bounded_unnest_issue(issue, step))
              Ok(@execution.BoundedUnnestContinue(progress~, work~)) =>
                Ok(SessionContinue(progress, work))
              Ok(@execution.BoundedUnnestComplete(output, progress~, work~)) =>
                Ok(SessionComplete(output, progress, work))
              Ok(@execution.BoundedUnnestFailed(issue, progress~, work~)) =>
                Ok(
                  SessionFailed(
                    bounded_unnest_issue(issue, step),
                    progress,
                    work,
                  ),
                )
              Ok(@execution.BoundedUnnestStopped(_, progress~, work~)) =>
                Ok(SessionStopped(progress, work))
            }
          },
          fn() { @bounded.request_cancel(control) },
          fn() {
            @execution.cleanup_bounded_unnest(active)
            .map(_ => !@execution.bounded_unnest_cleanup_pending(active))
            .map_err(issue => bounded_unnest_issue(issue, step))
          },
        ),
      ).map(owner => {
        owner.cleanup_continuation = Some(() => {
          @execution.bounded_unnest_cleanup_continuation(active)
        })
        owner
      })
    },
  )
}
