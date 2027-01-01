///|
/// Apply the sealed projection's earlier successful measurement to an empty
/// stream. A refusal to reuse leaves ordered admission in charge of diagnostics.
/// Limit this to existing backing: when any row could grow a reservation, the
/// ordered path must still run the acquisition and its checks at that row.
pub fn[T] reuse_completed_projection_measurement(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  bridge : ManagedProducerBridge[T],
) -> Result[Bool, ManagedOutputValueIssue] {
  // Completion closes the input read. The existing bridge still holds its
  // immutable receipt until scratch retires. Use only the recorded facts,
  // and only for the exact rows already funded by the completed receiver.
  guard bridge.finished &&
    bridge.handed_off is Some(_) &&
    bridge.input.output.material.receipt.references is ReferenceFree &&
    bridge.admitted.buffer.rows.is_empty() &&
    bridge.admitted.buffer.presence_rows.is_empty() &&
    bridge.rows.val is Some(imported) &&
    imported.projection_measure is Some({ funding: ProjectionImported(_), .. }) &&
    output.table is Some(AdmittedTable(table)) &&
    physical_equal(table.rows, imported.rows) &&
    table.projection_measure
    is Some({ funding: ProjectionOriginal(origin), .. }) &&
    stream.buffer.budget.retention is Some(growth) &&
    growth.output_origin is Some(receiver) &&
    same_output_workspace_original(origin, receiver) else {
    return Ok(false)
  }
  let source = bridge.input.output.material.receipt
  reuse_verified_projection_measurement(stream, output, source)
}

///|
fn reuse_verified_projection_measurement(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  source : ManagedOutputValueReceipt,
) -> Result[Bool, ManagedOutputValueIssue] {
  guard stream.open &&
    stream.buffer.open &&
    !stream.reading &&
    !stream.finish_started &&
    stream.active_uses == 0 &&
    stream.rows == 0 &&
    stream.issue is None &&
    stream.reference_rows.is_empty() &&
    stream.row_measurements is None &&
    stream.buffer.rows.is_empty() &&
    stream.buffer.presence_rows.is_empty() &&
    output.representation is None &&
    output.table is Some(AdmittedTable(table)) &&
    output.target == stream.target &&
    physical_equal(table.owner, stream.owner) &&
    physical_equal(
      completed_output_relation_schema(output),
      stream.buffer.schema,
    ) &&
    stream.completed_projection is Some((identity, target, count, 0)) &&
    target == output.target &&
    physical_equal(identity, output.completion.result_identity) &&
    table.projection_measure is Some(projection) &&
    source.row_measurements is None &&
    source.references is ReferenceFree &&
    source.storage_bytes is Some(storage) else {
    return Ok(false)
  }
  let row_scratch = source.row_scratch_bytes
  let schema = stream.buffer.schema
  let width = @schema.field_count(schema)
  let rows = table.rows.length()
  let capacity = stream.buffer.budget
  let budget = stream.measurement
  let (work, bytes, nodes) = source.measured
  guard rows > 0 &&
    rows == count &&
    rows == source.rows &&
    rows <= stream.max_rows &&
    stream.buffer.max_rows > 0 &&
    flat_projection_storage_schema(schema) &&
    capacity.row_scratch_start == Some((0, 0)) &&
    capacity.retention_funded == 0L &&
    capacity.retention is Some(growth) &&
    capacity.nodes == 0 &&
    capacity.text == 0 &&
    capacity.work == 0 &&
    capacity.external_work == 0 &&
    projection.usage == source.usage &&
    projection_usage_fits(projection, capacity.limits) &&
    work >= 0 &&
    work <= budget.work &&
    bytes >= 0 &&
    bytes <= budget.bytes &&
    nodes >= 0 &&
    nodes <= budget.nodes &&
    source.measured_depth <= budget.depth &&
    source.column_usage.length() == width &&
    source.column_maxima.length() == width &&
    source.column_nulls.length() == width &&
    source.column_maxima.all(maximum => maximum <= stream.max_value_bytes) &&
    row_scratch > 0L &&
    storage >= 0L &&
    funded_projection_completion(growth, row_scratch) is Some(_) else {
    return Ok(false)
  }
  let current = with_managed_output_scratch_use(stream, () => {
    completed_output_available(output)
  })
  if !current || !stream.open || !stream.buffer.open {
    return Err(Closed)
  }
  guard funded_projection_completion(growth, row_scratch) is Some(next) else {
    return Ok(false)
  }
  let usage = source.usage
  // The table was matched to this measurement when imported, and the exact
  // identity projection preserves every occurrence and its accounting order.
  // Scratch is already funded so applying these totals calls no Host port.
  growth.retained_outputs = Some(next)
  capacity.retention_funded = row_scratch
  capacity.row_scratch_peak = if rows == 1 {
    row_scratch
  } else {
    row_scratch / 2L
  }
  capacity.row_scratch_start = Some((usage.nodes, usage.text_bytes))
  capacity.row_scratch_storage = storage
  capacity.nodes = usage.nodes
  capacity.text = usage.text_bytes
  capacity.work = usage.work
  capacity.storage_nodes = usage.nodes
  capacity.storage_text = usage.text_bytes
  capacity.storage_bytes = storage
  budget.work -= work
  budget.bytes -= bytes
  budget.nodes -= nodes
  for column in 0..<width {
    stream.column_usage[column] = source.column_usage[column]
    stream.column_maxima[column] = source.column_maxima[column]
    stream.column_nulls[column] = source.column_nulls[column]
  }
  stream.rows = rows
  stream.completed_projection = Some((identity, target, rows, rows))
  Ok(true)
}

///|
fn funded_projection_completion(
  growth : WorkspaceGrowth,
  row_scratch : Int64,
) -> Int64? {
  guard !growth.failed &&
    !growth.busy &&
    growth.retained_outputs is Some(retained) &&
    checked_preparation_add_product(retained, row_scratch, 1L) is Some(next) &&
    (growth.reserve_retained is None || next <= growth.retained_funded) &&
    workspace_required_bytes(
      growth,
      growth.slots,
      growth.logical,
      growth.value_nodes,
      growth.text,
      growth.measured,
      next,
    )
    is Some(required) &&
    required <= growth.funded else {
    return None
  }
  Some(next)
}
