///|
/// Seal the typed results of both statements from one successful DuckDB read.
/// The caller owns that read. Its full input must already have passed Source
/// value and key admission. The output is a separate admitted Take buffer.
pub fn capture_duckdb_ordered_source(
  source : @sourcequery.SourceAcquisition,
  program : @context.ProgramSourceIdentity,
  generated : @execution.CompletionPreparation,
  query : @duckdb.NativeSourceOrder,
  input : @execution.SuppliedRelationRead,
  slice : @execution.AdmittedOutputRows,
  wire_limits : @execution.RowWireLimits,
  max_work : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  live : () -> Bool,
  registration~ : String? = None,
) -> Result[@query.CapturedInputSource, @query.CapturedSourceIssue] {
  let sequence = @execution.completion_preparation_sequence(generated)
  let target = @pipeline.Step(query.take_step)
  guard live() &&
    @duckdb.native_source_order_matches(
      query,
      source,
      @lower.sequence_owner(sequence),
    ) &&
    @lower.sequence_step(sequence, query.take_step)
    is Some(@lower.RowStep(take)) &&
    @lower.kernel_take(take) == Some((query.count, query.offset)) &&
    @sourcequery.source_acquisition_input(source) is @pipeline.Input(index) &&
    @execution.supplied_relation_read_matches_input(
      input,
      @lower.sequence_owner(sequence),
      index,
    ) else {
    return Err(@query.Unavailable)
  }
  let port = @execution.prepare_trusted_output_port_with_inputs(
    generated,
    target,
    max_entries,
    max_name_bytes,
    fn(rows : @execution.AdmittedOutputRows) {
      if live() &&
        @execution.supplied_relation_read_available(input) &&
        physical_equal(rows, slice) {
        Some(slice)
      } else {
        None
      }
    },
    inputs=[@execution.trusted_output_supplied_relation_input(input)],
  ).map_err(issue => @query.Completion(issue))
  let output = match
    port.bind(port => {
      @execution.complete_trusted_output(port, slice).map_err(issue => {
        @query.Completion(issue)
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let wire_bytes = match
    @execution.identify_completed_rows(output, wire_limits) {
    Ok(value) => @execution.row_wire_usage(value).0
    Err(_) => return Err(@query.Unavailable)
  }
  let receipt : @query.VerifiedOrderedSourceOutput = {
    input,
    output,
    matching_rows: @execution.supplied_relation_read_row_count(input).to_int64(),
    wire_bytes,
  }
  @query.prepare_trusted_ordered_source_capture(
    source,
    program,
    sequence,
    take,
    max_work,
    fn(proof : @query.VerifiedOrderedSourceOutput) {
      if live() && physical_equal(receipt, proof) {
        Some(receipt)
      } else {
        None
      }
    },
    pushdown=registration.map(name => {
      registration: name,
      steps: query.pushdown_steps,
    }),
  ).bind(port => @query.capture_verified_ordered_source(port, receipt))
}

///|
/// Complete the checked Take without constructing any supplied input read.
pub fn capture_validated_duckdb_query(
  validation : @duckdb.OrderedValidation,
  program : @context.ProgramSourceIdentity,
  generated : @execution.CompletionPreparation,
  slice : @execution.AdmittedOutputRows,
  validated_rows : Int32,
  wire : @execution.RowWireLimits,
  max_work : Int32,
  registration : String,
  live : () -> Bool,
) -> Result[
  (@query.CapturedInputSource, @execution.RowWireIdentity),
  @query.CapturedSourceIssue,
] {
  let query = validation.query
  let sequence = @execution.completion_preparation_sequence(generated)
  guard live() &&
    @duckdb.native_source_order_matches(
      query,
      query.source,
      @lower.sequence_owner(sequence),
    ) &&
    @lower.sequence_step(sequence, query.take_step)
    is Some(@lower.RowStep(take)) &&
    @lower.kernel_take(take) == Some((query.count, query.offset)) else {
    return Err(@query.Unavailable)
  }
  @execution.prepare_trusted_output_port(
    generated,
    @pipeline.Step(query.take_step),
    wire.max_columns,
    wire.max_bytes,
    fn(rows : @execution.AdmittedOutputRows) {
      if physical_equal(rows, slice) && live() {
        Some(slice)
      } else {
        None
      }
    },
  )
  .bind(port => @execution.complete_trusted_output(port, slice))
  .map_err(issue => @query.Completion(issue))
  .bind(output => {
    @query.capture_trusted_ordered_query(
      query.source,
      program,
      sequence,
      take,
      max_work,
      output,
      validated_rows,
      wire,
      { registration, steps: query.pushdown_steps, },
      live,
    )
  })
}
