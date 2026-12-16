///|
pub struct NativeCapacity {
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
/// Declared bounded receiver/receipt capacity, not allocator usage or RSS.
/// Admitted native result batches remain represented after source cleanup.
pub fn configured_native_capacity(
  setup : NativeHostConfiguration,
) -> NativeCapacity? {
  let limits = setup.limits
  if !setup.funded_receipt {
    return prepared_native_capacity(limits)
  }
  native_capacity({
    ..limits,
    physical: { max_rows: 0, max_cells: 0, max_nodes: 0, max_text_bytes: 0, },
    measurement: { ..limits.measurement, max_bytes: 0, max_nodes: 0, },
    completion: {
      ..limits.completion,
      receipts: { ..limits.completion.receipts, max_bytes: 0, max_nodes: 0, },
      max_retained_wire_bytes: 0,
    },
    retention: { ..limits.retention, max_nodes: 0, max_text_bytes: 0, },
    output_rows: 0,
  })
}

///|
/// Extend the existing receiver allowance by the next scalar frame. A batch,
/// native receipt and retained row representation can coexist. The same slot
/// and text allowances as the fixed receiver cover those representations,
/// while the initial configuration already covers the transient transport.
pub fn native_receipt_frame_capacity(
  rows : Int32,
  columns : Int32,
  wire_bytes : Int32,
) -> NativeCapacity? {
  if rows < 0 || columns < 0 || wire_bytes < 0 {
    return None
  }
  let rows = rows.to_int64()
  let bytes = wire_bytes.to_int64()
  guard @execution.checked_preparation_add_product(0L, rows, columns.to_int64())
    is Some(cells) &&
    @execution.checked_preparation_add_product(rows * 2L, cells, 3L)
    is Some(retained_slots) &&
    @execution.checked_preparation_add_product(rows * 2L, cells, 2L)
    is Some(execution_slots) &&
    @execution.checked_preparation_add_product(
      bytes * 24L,
      retained_slots,
      256L,
    )
    is Some(retained_bytes) &&
    @execution.checked_preparation_add_product(
      bytes * 16L,
      execution_slots,
      256L,
    )
    is Some(execution_bytes) else {
    return None
  }
  Some({ retained_bytes, execution_bytes, })
}

///|
/// Size the declared Native receiver before candidate selection. This is
/// capacity preparation only: limits confer neither a choice nor read authority.
pub fn prepared_native_capacity(limits : NativeHostLimits) -> NativeCapacity? {
  native_capacity(limits)
}

///|
/// Retained streaming keeps evidence and schema metadata, not receipt batches
/// or an admitted row table. The Node receiving boundary enforces transport
/// frame limits and caps its output buffer by the same byte allowance.
pub fn configured_retained_native_capacity(
  setup : NativeHostConfiguration,
) -> NativeCapacity? {
  retained_native_capacity(setup.limits)
}

///|
fn retained_native_capacity(l : NativeHostLimits) -> NativeCapacity? {
  guard native_capacity(l) is Some(full) else { return None }
  let c = l.completion
  let facts = @query.captured_source_relation_dependency_usage_capacity()
  let mut retained = @execution.execution_capacity_retained_bytes(facts)
  for
    n in [
      l.transport.max_columns,
      l.transport.max_columns,
      l.transport.max_columns,
      l.transport.max_columns,
      l.output_entries,
      c.records.max_nodes,
      c.records.max_nodes,
      c.records.max_nodes,
      c.capture.max_nodes,
    ] {
    retained += 256L * n.to_int64()
  }
  for
    n in [
      l.output_name_bytes,
      c.records.max_bytes,
      c.records.max_bytes,
      c.records.max_bytes,
      c.capture.max_bytes,
    ] {
    retained += 8L * n.to_int64()
  }
  // Raw JSON, source cursors, admitted values and transient conversion nodes
  // coexist only for one bounded frame. Cumulative counters in physical,
  // measurement and retention limits are not simultaneously retained values.
  let mut scratch = @execution.execution_capacity_execution_bytes(facts)
  for
    n in [
      l.transport.max_nodes.to_int64() * 4L,
      l.transport.max_rows.to_int64() * 2L,
      l.transport.max_columns.to_int64() * 6L,
      l.measurement.max_depth.to_int64(),
      c.receipts.max_depth.to_int64(),
      l.retention.max_depth.to_int64(),
      c.records.max_nodes.to_int64() * 2L,
      c.capture.max_nodes.to_int64() * 2L,
    ] {
    if n < 0L {
      return None
    }
    scratch += n * 256L
  }
  for
    n in [
      l.transport.max_bytes.to_int64() * 4L,
      l.transport.max_text_bytes.to_int64() * 4L,
      c.records.max_bytes.to_int64() * 2L,
      c.capture.max_bytes.to_int64() * 2L,
      l.output_name_bytes.to_int64() * 2L,
    ] {
    scratch += n * 8L
  }
  // For a tiny whole input, retaining every possible receipt is another valid
  // upper bound and can be smaller than the generic batch working allowance.
  let full_scratch = full.execution_bytes +
    (if full.retained_bytes > retained {
      full.retained_bytes - retained
    } else {
      0L
    })
  Some({
    retained_bytes: retained,
    execution_bytes: if full_scratch < scratch {
      full_scratch
    } else {
      scratch
    },
  })
}

///|
fn native_capacity(l : NativeHostLimits) -> NativeCapacity? {
  let c = l.completion
  // This same capture may hand off one retained Effect identity. Its fixed
  // encoder facts remain with the existing Source holding, including in Node
  // and Resident consumers. No second allocation owner or larger limit.
  let facts = @query.captured_source_relation_dependency_usage_capacity()
  let mut retained = @execution.execution_capacity_retained_bytes(facts)
  let mut scratch = @execution.execution_capacity_execution_bytes(facts)
  for
    n in [
      l.physical.max_rows,
      l.physical.max_cells,
      l.physical.max_nodes,
      l.retention.max_nodes,
      l.output_rows,
      l.output_entries,
      c.records.max_nodes,
      c.records.max_nodes,
      c.records.max_nodes,
      c.capture.max_nodes,
    ] {
    if n < 0 {
      return None
    }
    retained += 256L * n.to_int64()
  }
  for
    n in [
      l.physical.max_text_bytes,
      l.retention.max_text_bytes,
      l.output_name_bytes,
      c.max_retained_wire_bytes,
      c.records.max_bytes,
      c.records.max_bytes,
      c.records.max_bytes,
      c.capture.max_bytes,
    ] {
    if n < 0 {
      return None
    }
    retained += 8L * n.to_int64()
  }
  for
    n in [
      l.transport.max_nodes,
      l.transport.max_rows,
      l.transport.max_columns,
      l.measurement.max_nodes,
      l.measurement.max_depth,
      c.receipts.max_nodes,
      c.receipts.max_depth,
      c.receipts.max_columns,
      c.records.max_depth,
      c.records.max_fields,
      c.records.max_parameters,
      c.capture.max_depth,
      l.retention.max_depth,
    ] {
    if n < 0 {
      return None
    }
    scratch += 256L * n.to_int64()
  }
  for
    n in [
      l.transport.max_bytes,
      l.transport.max_text_bytes,
      l.measurement.max_bytes,
      c.receipts.max_bytes,
    ] {
    if n < 0 {
      return None
    }
    scratch += 8L * n.to_int64()
  }
  Some({ retained_bytes: retained, execution_bytes: scratch, })
}
