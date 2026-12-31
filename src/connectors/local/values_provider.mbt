///|
fn bounded_values_issue(
  issue : @execution.BoundedValuesIssue,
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
fn values_provider(
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> ManagedProvider {
  managed_provider_with_inputs(
    sequence => {
      @execution.generated_sequence_step_index_at(sequence, 0) is Some(_) &&
      @execution.generated_sequence_step_index_at(sequence, 1) is None &&
      @execution.generated_sequence_step_at(sequence, 0)
      is Some(@lower.ValuesStep(_))
    },
    sequence => {
      @execution.generated_bounded_sequence_capacity(
        sequence, limits, measurement,
      )
    },
    (sequence, inputs, max_rows, max_value_bytes, execution) => {
      guard inputs is [] &&
        @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      let control = @bounded.control()
      let active = match
        @execution.start_bounded_values(
          control,
          sequence,
          max_rows,
          execution.rows.input_values,
          execution.rows.output_values,
          execution.max_work,
          execution.max_frames,
          execution.rows.operation_entries,
          max_value_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(bounded_values_issue(issue, step))
      }
      Ok(
        bounded_session_execution(
          quantum => {
            match @execution.advance_bounded_values(active, quantum) {
              Err(issue) => Err(bounded_values_issue(issue, step))
              Ok(@execution.BoundedValuesContinue(progress~, work~)) =>
                Ok(SessionContinue(progress, work))
              Ok(@execution.BoundedValuesComplete(output, progress~, work~)) =>
                Ok(SessionComplete(output, progress, work))
              Ok(@execution.BoundedValuesFailed(issue, progress~, work~)) =>
                Ok(
                  SessionFailed(
                    bounded_values_issue(issue, step),
                    progress,
                    work,
                  ),
                )
              Ok(@execution.BoundedValuesStopped(_, progress~, work~)) =>
                Ok(SessionStopped(progress, work))
            }
          },
          fn() { @bounded.request_cancel(control) },
          fn() {
            @execution.cleanup_bounded_values(active)
            .map(_ => !@execution.bounded_values_cleanup_pending(active))
            .map_err(issue => bounded_values_issue(issue, step))
          },
        ),
      )
    },
  )
}
