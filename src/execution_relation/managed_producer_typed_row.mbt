///|
priv struct ManagedProducerTypedRows {
  original : CompletedOutput
  positions : FixedArray[Int32]?
  limits : RetainedRowDecodeLimits
}

///|
fn managed_typed_schema_column(
  schema : @schema.Schema,
  name : String,
) -> Int32? {
  let mut lo = 0
  let mut hi = @schema.field_count(schema)
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let candidate = @schema.field_reference_name_at(schema, mid).unwrap()
    if @canonical.compare_utf16(candidate, name) < 0 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if @schema.field_reference_name_at(schema, lo) == Some(name) {
    Some(lo)
  } else {
    None
  }
}

///|
fn[T] managed_typed_bridge_available(bridge : ManagedProducerBridge[T]) -> Bool {
  !bridge.finished &&
  bridge.live.val &&
  managed_producer_read_available(bridge.input)
}

///|
/// Bind the exact immutable producer and its column correspondence once. The
/// binding owns no cell backing and does not grant a current read.
pub fn[T] bind_managed_producer_typed_rows(
  bridge : ManagedProducerBridge[T],
  original : CompletedOutput,
  limits : RetainedRowDecodeLimits,
  reserve : (Int64) -> Bool,
) -> Bool {
  guard bridge.typed_rows is None &&
    bridge.imported_rows == 0 &&
    managed_typed_bridge_available(bridge) &&
    bridge.input.output.material.receipt.completed_projection
    is Some((identity, target)) &&
    physical_equal(identity, original.completion.result_identity) &&
    target == original.target &&
    completed_output_available(original) &&
    original.table is Some(table) &&
    limits.max_bytes >= 0 &&
    limits.max_nodes > 0 &&
    limits.max_text_bytes >= 0 &&
    limits.max_depth >= 0 &&
    limits.max_depth <= 64 else {
    return false
  }
  let schema = bridge.input.output.material.receipt.schema
  let width = @schema.field_count(schema)
  let names = RelationRows::field_names(table)
  guard names.length() == width &&
    width == IndexedRows::column_count(table) &&
    width <= limits.max_nodes else {
    return false
  }
  let mut ordered = true
  for column, name in names {
    if @schema.field_reference_name_at(schema, column) != Some(name) {
      ordered = false
      break
    }
  }
  let depth = limits.max_depth.to_int64()
  // One bound row operation and its synchronous measuring writer and emit
  // cursor. Each open level may hold a wire frame and a pending emit frame.
  // Keys on the row use the ordered writer lane and retain no key Map.
  guard preparation_representation_cost({
      record_headers: 12L + 4L * depth + (if ordered { 0L } else { 2L }),
      reference_slots: 16L + 8L * depth,
      scalar_words: 20L +
      6L * depth +
      (if ordered { 0L } else { width.to_int64() }),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    reserve(bytes) &&
    bridge.typed_rows is None &&
    bridge.imported_rows == 0 &&
    managed_typed_bridge_available(bridge) &&
    completed_output_available(original) else {
    return false
  }
  let positions = if ordered {
    None
  } else {
    let positions = FixedArray::make(width, -1)
    for column, name in names {
      guard managed_typed_schema_column(schema, name) is Some(index) &&
        positions[index] < 0 else {
        return false
      }
      positions[index] = column
    }
    Some(positions)
  }
  bridge.typed_rows = Some({ original, positions, limits, })
  true
}

///|
// The caller has proved that each row has all the same fields and only scalar
// leaves. Sum their measured wire bytes and measure the shared row framing.
fn managed_dense_transfer_bytes(receipt : ManagedOutputValueReceipt) -> Int64? {
  let width = @schema.field_count(receipt.schema)
  if receipt.rows < 0 || receipt.column_usage.length() != width {
    return None
  }
  try {
    let writer = @encode.measuring_writer(2147483647, 2147483647, 1)
    @encode.begin_ordered_object(writer)
    let mut cells = 0L
    for index in 0..<width {
      let (bytes, nodes) = receipt.column_usage[index]
      guard nodes == receipt.rows &&
        bytes >= 0 &&
        @schema.field_reference_name_at(receipt.schema, index) is Some(name) else {
        return None
      }
      cells += bytes.to_int64()
      @encode.ordered_key(writer, name)
      @encode.null_value(writer)
    }
    @encode.end_object(writer)
    let (bytes, _, _) = @encode.finish_measurement_usage(writer)
    let framing = bytes.to_int64() - 4L * width.to_int64()
    checked_preparation_add_product(cells, framing, receipt.rows.to_int64())
  } catch {
    _ => None
  }
}

///|
// The bound transfer already owns the schema, receipt and measuring cursor.
// The new view owns an empty presence array, AdmittedOutputRows (seven
// references), its measure (usage, depth, funding), two Some wrappers and
// the imported funding tag with the original byte count.
fn managed_shared_view_bytes() -> Int64? {
  guard preparation_array_representation(1L, 0L, false) is Some(empty) else {
    return None
  }
  preparation_representation_cost({
    ..empty,
    record_headers: empty.record_headers + 5L,
    reference_slots: empty.reference_slots + 11L,
    scalar_words: empty.scalar_words + 5L,
  })
}

///|
/// Share only the sealed scalar rows of the nominal checked producer. The
/// receiving mutable buffer remains empty, including during failed handoff.
pub fn[T] share_managed_producer_typed_rows(
  bridge : ManagedProducerBridge[T],
  current : () -> Bool,
  fund : (Int32, ValueUsage, Int64, Int64) -> Bool,
) -> Result[Bool, ManagedProducerBridgeIssue] {
  guard bridge.typed_rows is Some(plan) &&
    plan.positions is None &&
    bridge.input.output.material.receipt.references is ReferenceFree &&
    bridge.imported_rows == 0 &&
    bridge.rows.val is None &&
    plan.original.table is Some(AdmittedTable(table)) else {
    return Ok(false)
  }
  let original = plan.original
  let receipt = bridge.input.output.material.receipt
  let schema = bridge.admitted.buffer.schema
  let width = @schema.field_count(schema)
  let rows = receipt.rows
  let usage = receipt.usage
  let budget = bridge.admitted.buffer.budget
  // bind_managed_producer_typed_rows tied this receipt's exact admitted
  // output to the immutable original. A flat required schema determines
  // the same depth bound without another walk or another stored measure.
  let measure = match table.projection_measure {
    Some(value) => value
    None =>
      {
        usage,
        depth: if width == 0 {
          1
        } else {
          2
        },
        funding: ProjectionUnfunded,
      }
  }
  guard physical_equal(schema, receipt.schema) &&
    physical_equal(schema, completed_output_relation_schema(original)) &&
    flat_projection_storage_schema(schema) &&
    rows > 0 &&
    rows == table.rows.length() &&
    rows <= bridge.admitted.buffer.max_rows &&
    usage == measure.usage &&
    usage.nodes.to_int64() == rows.to_int64() * (1L + width.to_int64()) &&
    projection_usage_fits(measure, budget.limits) &&
    budget.limits.max_depth >= 2 &&
    1L + 2L * width.to_int64() <= plan.limits.max_nodes.to_int64() &&
    plan.limits.max_depth >= 2 &&
    managed_output_value_row_wire_bound(
      receipt,
      None,
      width,
      Int32::min(plan.limits.max_bytes, plan.limits.max_text_bytes),
    )
    is Some(_) &&
    receipt.storage_bytes is Some(backing) &&
    managed_shared_view_bytes() is Some(view_bytes) &&
    managed_dense_transfer_bytes(receipt) is Some(transfer_bytes) else {
    return Ok(false)
  }
  // A compact external representation need not cover the dense in-memory
  // rows. In that case the receiver must fund its own measured copy.
  guard managed_completed_output_storage_bytes(bridge.input.output)
    is Some(held) else {
    return Err(Unavailable)
  }
  if held < backing {
    return Ok(false)
  }
  if !current() ||
    !managed_typed_bridge_available(bridge) ||
    !completed_output_available(original) {
    return Err(Unavailable)
  }
  if !fund(rows, usage, view_bytes, transfer_bytes) {
    return Err(Admission(CaptureLimit))
  }
  if !current() ||
    !managed_typed_bridge_available(bridge) ||
    !completed_output_available(original) ||
    !(bridge.typed_rows is Some(bound) && physical_equal(bound, plan)) ||
    bridge.imported_rows != 0 ||
    bridge.rows.val is Some(_) ||
    !bridge.admitted.buffer.open ||
    bridge.admitted.buffer.reading ||
    !bridge.admitted.buffer.rows.is_empty() {
    return Err(Unavailable)
  }
  let admitted = bridge.admitted
  bridge.rows.val = Some({
    owner: admitted.owner,
    target: admitted.target,
    schema,
    rows: table.rows,
    presence_rows: [],
    usage,
    projection_measure: Some({
      ..measure,
      funding: ProjectionImported(backing),
    }),
  })
  bridge.imported_rows = rows
  Ok(true)
}

///|
/// The measured envelope and the copied DATA bound for one sequential row.
struct MeasuredManagedProducerRow[T] {
  bridge : ManagedProducerBridge[T]
  row : Int32
  bytes : Int32
  retained_nodes : Int64
  retained_text : Int64
  scratch : Int64
}

///|
pub fn[T] measured_managed_producer_row_usage(
  row : MeasuredManagedProducerRow[T],
) -> (Int64, Int64, Int64, Int64) {
  (row.bytes.to_int64(), row.retained_nodes, row.retained_text, row.scratch)
}

///|
/// Measure the old wire envelope and the receiving row's typed construction
/// bound together. Retained leaves are shared, including checked references.
pub fn[T] measure_managed_producer_typed_row(
  bridge : ManagedProducerBridge[T],
  row : Int32,
) -> MeasuredManagedProducerRow[T]? {
  guard bridge.typed_rows is Some(plan) &&
    row == bridge.imported_rows &&
    managed_typed_bridge_available(bridge) &&
    check_completed_row_wire_input(
      plan.original,
      row,
      plan.limits.max_bytes,
      plan.limits.max_nodes,
      plan.limits.max_depth,
    )
    is Ok(table) else {
    return None
  }
  let schema = bridge.input.output.material.receipt.schema
  let width = @schema.field_count(schema)
  let limits = plan.limits
  try {
    let writer = @encode.measuring_row_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      limits.max_text_bytes,
    )
    let mut absent = 0L
    let mut absent_names = 0L
    @encode.begin_ordered_object(writer)
    for index in 0..<width {
      let name = @schema.field_reference_name_at(schema, index).unwrap()
      let column = match plan.positions {
        Some(positions) => positions[index]
        None => index
      }
      if IndexedRows::cell_present(table, row, column) {
        @encode.ordered_key(writer, name)
        emit_runtime_value(IndexedRows::read_cell(table, row, column), writer)
      } else {
        guard @scalar.admit_utf8_length(name, 2147483647) is Ok(bytes) else {
          return None
        }
        absent += 1L
        absent_names += bytes.to_int64()
      }
    }
    @encode.end_object(writer)
    let (bytes, nodes, text) = @encode.finish_row_measurement_usage(writer)
    // Admission also measures two presence nodes and a name for each absent
    // field. These are not part of the transferred JSON byte debit.
    let retained_nodes = nodes.to_int64() + 2L * absent
    // A Reference's logical text charge includes its entire canonical
    // envelope. The measured wire bounds this on an exact-reference receipt.
    let (reference_entries, reference_arrays, text_bound) = if bridge.input.output.material.receipt.references
      is ExactRows(_) {
      (2L * nodes.to_int64(), 2L, bytes.to_int64())
    } else {
      (0L, 0L, text.to_int64())
    }
    let retained_text = text_bound + absent_names
    // Coexisting supplied CheckedValue slots, admission row arrays, and
    // recheck controls. Only an exact-reference receipt may allocate a
    // reference traversal stack and an array of discovered handles.
    guard preparation_array_representation(
        3L + reference_arrays,
        3L * width.to_int64() + reference_entries,
        true,
      )
      is Some(arrays) &&
      preparation_representation_cost({
        ..arrays,
        record_headers: arrays.record_headers + 2L * width.to_int64(),
        reference_slots: arrays.reference_slots + 3L * width.to_int64(),
      })
      is Some(cells) &&
      execution_capacity_inventory_add(
        cells,
        DecodedTextBytes,
        retained_text,
        1,
      )
      is Some(scratch) else {
      return None
    }
    Some({ bridge, row, bytes, retained_nodes, retained_text, scratch, })
  } catch {
    _ => None
  }
}

///|
/// Recheck availability after reservation and copy the already-bound row into
/// the destination's original schema and cumulative admission budget.
pub fn[T] append_managed_producer_typed_row(
  measured : MeasuredManagedProducerRow[T],
) -> Result[Unit, ManagedProducerBridgeIssue] {
  let { bridge, row, .. } = measured
  guard bridge.typed_rows is Some(plan) &&
    row == bridge.imported_rows &&
    managed_typed_bridge_available(bridge) &&
    completed_output_available(plan.original) &&
    plan.original.table is Some(table) else {
    close_managed_producer_bridge(bridge)
    return Err(Unavailable)
  }
  let schema = bridge.input.output.material.receipt.schema
  match managed_producer_typed_cells(bridge, plan, table, row, schema) {
    Some(values) => append_managed_producer_bridge_cells(bridge, schema, values)
    None => {
      close_managed_producer_bridge(bridge)
      Err(Wire(InvalidShape))
    }
  }
}

///|
fn[T] managed_producer_typed_cells(
  bridge : ManagedProducerBridge[T],
  plan : ManagedProducerTypedRows,
  table : CompletedTable,
  row : Int32,
  schema : @schema.Schema,
) -> Array[@admitted.CheckedValue?]? {
  let width = @schema.field_count(schema)
  let reference_cells = match bridge.input.output.material.receipt.references {
    ExactRows(rows) => {
      guard rows.get(row) is Some(cells) && cells.length() == width else {
        return None
      }
      Some(cells)
    }
    ReferenceFree => None
  }
  let limits = plan.limits
  let admission : @admitted.Limits = {
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_text_bytes: limits.max_text_bytes,
  }
  let result = []
  for index in 0..<width {
    let field = @schema.field_at(schema, index).unwrap()
    let column = match plan.positions {
      Some(positions) => positions[index]
      None => index
    }
    let expected = reference_cells.map(cells => cells[index])
    if !IndexedRows::cell_present(table, row, column) {
      if field.presence == @schema.Required ||
        (expected is Some(refs) && !refs.is_empty()) {
        return None
      }
      result.push(None)
      continue
    }
    let value = match IndexedRows::read_cell(table, row, column) {
      Null => Some(@admitted.null_value())
      Boolean(value) => Some(@admitted.boolean_value(value))
      Number(value) => @admitted.number_value(value)
      Text(value) => @admitted.text_value(value, limits.max_text_bytes)
      Captured(value) => Some(value)
    }
    guard value is Some(value) &&
      @admitted.recheck_runtime_value(value, field.contract, admission)
      is Some(checked) else {
      return None
    }
    // ReferenceFree has a complete schema proof. Contract recheck already
    // rejects invalid values, including references hidden in logical JSON.
    if expected is Some(refs) {
      match value {
        @admitted.Reference(_) | @admitted.Array(_) | @admitted.Object(_) => {
          guard collect_managed_references(value, limits.max_nodes)
            is Some(found) &&
            found.length() == refs.length() else {
            return None
          }
          for index in 0..<refs.length() {
            if !physical_equal(refs[index], found[index]) {
              return None
            }
          }
        }
        _ => if !refs.is_empty() { return None }
      }
    }
    result.push(Some(checked))
  }
  Some(result)
}
