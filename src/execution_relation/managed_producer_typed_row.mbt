///|
/// Only the original immutable projection that sealed this producer's exact
/// occurrence may supply a typed row. An occurrence alone grants no read.
fn[T] original_managed_producer_row(
  bridge : ManagedProducerBridge[T],
  original : CompletedOutput,
  row : Int32,
) -> Bool {
  !bridge.finished &&
  bridge.live.val &&
  row == bridge.imported_rows &&
  managed_producer_read_available(bridge.input) &&
  bridge.input.output.material.receipt.completed_projection
  is Some((identity, target)) &&
  physical_equal(identity, original.completion.result_identity) &&
  target == original.target
}

///|
/// One measured, ordered row from the exact live receiving bridge.
struct MeasuredManagedProducerRow[T] {
  bridge : ManagedProducerBridge[T]
  original : CompletedOutput
  row : Int32
  limits : RetainedRowDecodeLimits
  bytes : Int32
}

///|
pub fn[T] measured_managed_producer_row_bytes(
  row : MeasuredManagedProducerRow[T],
) -> Int32 {
  row.bytes
}

///|
/// Measure the old row's physical envelope before reserving receiver storage.
/// Member order changes neither byte count nor decoded shape. Only keys and
/// values of the live checked table are visited and no row text is retained.
pub fn[T] measure_managed_producer_typed_row(
  bridge : ManagedProducerBridge[T],
  original : CompletedOutput,
  row : Int32,
  limits : RetainedRowDecodeLimits,
) -> MeasuredManagedProducerRow[T]? {
  guard original_managed_producer_row(bridge, original, row) &&
    limits.max_depth <= 64 &&
    check_completed_row_wire_input(
      original,
      row,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(table) else {
    return None
  }
  let names = RelationRows::field_names(table)
  if names.length() != IndexedRows::column_count(table) ||
    names.length() > limits.max_nodes {
    return None
  }
  try {
    let writer = @encode.measuring_row_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      limits.max_text_bytes,
    )
    @encode.begin_object(writer)
    for column, name in names {
      if IndexedRows::cell_present(table, row, column) {
        @encode.key(writer, name)
        emit_runtime_value(IndexedRows::read_cell(table, row, column), writer)
      }
    }
    @encode.end_object(writer)
    let (bytes, _, _) = @encode.finish_measurement_usage(writer)
    Some({ bridge, original, row, limits, bytes, })
  } catch {
    _ => None
  }
}

///|
/// Copy from the same typed projection after the receiver's reservation.
/// Admission still rebinds to the destination schema and cumulative budget.
pub fn[T] append_managed_producer_typed_row(
  measured : MeasuredManagedProducerRow[T],
) -> Result[Unit, ManagedProducerBridgeIssue] {
  let { bridge, original, row, limits, .. } = measured
  guard original_managed_producer_row(bridge, original, row) &&
    completed_output_available(original) &&
    original.table is Some(table) else {
    close_managed_producer_bridge(bridge)
    return Err(Unavailable)
  }
  let schema = bridge.input.output.material.receipt.schema
  match managed_producer_typed_cells(bridge, table, row, schema, limits) {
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
  table : CompletedTable,
  row : Int32,
  schema : @schema.Schema,
  limits : RetainedRowDecodeLimits,
) -> Array[@admitted.CheckedValue?]? {
  let names = RelationRows::field_names(table)
  let width = @schema.field_count(schema)
  guard names.length() == width else { return None }
  // Most original tables already use checked schema order. Authored layouts
  // can hold the same checked columns in a different physical order.
  let mut positions : Map[String, Int32]? = None
  for index in 0..<width {
    if names[index] !=
      @schema.reference_name(@schema.field_at(schema, index).unwrap().name) {
      let map : Map[String, Int32] = Map([])
      for column, name in names {
        map[name] = column
      }
      if map.length() != width {
        return None
      }
      positions = Some(map)
      break
    }
  }
  let reference_cells = match bridge.references {
    ExactRows => {
      guard bridge.input.output.material.receipt.reference_rows.get(row)
        is Some(cells) &&
        cells.length() == width else {
        return None
      }
      Some(cells)
    }
    ReferenceFree => None
  }
  let admission : @admitted.Limits = {
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_text_bytes: limits.max_text_bytes,
  }
  let result = []
  for index in 0..<width {
    let field = @schema.field_at(schema, index).unwrap()
    let column = match positions {
      None => index
      Some(map) => {
        guard map.get(@schema.reference_name(field.name)) is Some(column) else {
          return None
        }
        column
      }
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
    match value {
      @admitted.Reference(_) | @admitted.Array(_) | @admitted.Object(_) => {
        guard collect_managed_references(value, limits.max_nodes) is Some(found) else {
          return None
        }
        let count = expected.map(refs => refs.length()).unwrap_or(0)
        if found.length() != count {
          return None
        }
        if expected is Some(refs) {
          for index in 0..<count {
            if !physical_equal(refs[index], found[index]) {
              return None
            }
          }
        }
      }
      _ => if expected is Some(refs) && !refs.is_empty() { return None }
    }
    result.push(Some(checked))
  }
  Some(result)
}
