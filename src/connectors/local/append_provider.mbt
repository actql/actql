///|
fn bounded_append_issue(
  issue : @execution.BoundedAppendIssue,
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
fn append_provider(
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> ManagedProvider {
  managed_provider_with_inputs(
    sequence => {
      guard @execution.generated_sequence_step_index_at(sequence, 0)
        is Some(step) &&
        @execution.generated_sequence_step_index_at(sequence, 1) is None &&
        @execution.generated_sequence_step_at(sequence, 0)
        is Some(@lower.AppendStep(_)) else {
        return false
      }
      @lower.node_at(
        @lower.bound_preparation(@execution.generated_sequence_owner(sequence)),
        step,
      )
      is Some(_)
    },
    sequence => {
      @execution.generated_bounded_sequence_capacity(
        sequence, limits, measurement,
      )
    },
    (sequence, inputs, _max_rows, max_value_bytes, execution) => {
      guard inputs is [left, right] &&
        managed_provider_trusted_relation(left) is Some(left) &&
        managed_provider_trusted_relation(right) is Some(right) &&
        @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      let control = @bounded.control()
      let active = match
        @execution.start_bounded_append(
          control,
          sequence,
          left,
          right,
          execution.rows.max_rows,
          execution.rows.input_values,
          execution.rows.output_values,
          execution.max_work,
          execution.max_frames,
          execution.rows.operation_entries,
          max_value_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(bounded_append_issue(issue, step))
      }
      Ok(
        bounded_session_execution(
          quantum => {
            match @execution.advance_bounded_append(active, quantum) {
              Err(issue) => Err(bounded_append_issue(issue, step))
              Ok(@execution.BoundedAppendContinue(progress~, work~)) =>
                Ok(SessionContinue(progress, work))
              Ok(@execution.BoundedAppendComplete(output, progress~, work~)) =>
                Ok(SessionComplete(output, progress, work))
              Ok(@execution.BoundedAppendFailed(issue, progress~, work~)) =>
                Ok(
                  SessionFailed(
                    bounded_append_issue(issue, step),
                    progress,
                    work,
                  ),
                )
              Ok(@execution.BoundedAppendStopped(_, progress~, work~)) =>
                Ok(SessionStopped(progress, work))
            }
          },
          fn() { @bounded.request_cancel(control) },
          fn() {
            @execution.cleanup_bounded_append(active)
            .map(_ => !@execution.bounded_append_cleanup_pending(active))
            .map_err(issue => bounded_append_issue(issue, step))
          },
        ),
      )
    },
  )
}
