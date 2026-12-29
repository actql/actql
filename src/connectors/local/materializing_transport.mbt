///|
pub fn local_import_start_retention_capacity(
  limits : LocalImportLimits,
) -> Int64? {
  local_import_retention_capacity({
    max_rows: 0,
    values: { ..limits.values, max_nodes: 0, max_text_bytes: 0, },
    wire: { ..limits.wire, max_bytes: 0, max_nodes: 0, },
    row: { ..limits.row, max_bytes: 1, max_nodes: 0, max_text_bytes: 0, },
    max_batch_bytes: 1,
  })
}

///|
fn local_import_next_copy_counts(
  limits : LocalImportLimits,
  rows : Int64,
  nodes : Int64,
  text : Int64,
  value_nodes : Int64,
  value_text : Int64,
) -> (Int64, Int64, Int64)? {
  let max_rows = limits.max_rows.to_int64()
  let max_nodes = limits.values.max_nodes.to_int64()
  let max_text = limits.values.max_text_bytes.to_int64()
  guard rows >= 0L &&
    rows <= max_rows &&
    nodes >= 0L &&
    nodes <= max_nodes &&
    text >= 0L &&
    text <= max_text &&
    value_nodes >= 0L &&
    value_text >= 0L else {
    return None
  }
  let next_rows = rows + Int64::min(1L, max_rows - rows)
  let next_nodes = nodes + Int64::min(value_nodes, max_nodes - nodes)
  let next_text = text + Int64::min(value_text, max_text - text)
  Some((next_rows, next_nodes, next_text))
}

///|
// The default copies the previous wire-based bound. Presence-aware consumers
// can supply an independently bounded retained row inventory without changing
// the decoder's complete wire extent. Each bridge keeps its own prefix.
pub fn local_import_next_retention_extent(
  limits : LocalImportLimits,
  rows : Int64,
  nodes : Int64,
  text : Int64,
  wire_bytes : Int64,
  pending_value_nodes~ : Int64? = None,
  pending_value_text~ : Int64? = None,
) -> (Int64, Int64, Int64, Int64)? {
  guard wire_bytes >= 0L &&
    local_import_next_copy_counts(
      limits,
      rows,
      nodes,
      text,
      pending_value_nodes.unwrap_or(wire_bytes),
      pending_value_text.unwrap_or(wire_bytes),
    )
    is Some((next_rows, next_nodes, next_text)) else {
    return None
  }
  guard local_import_start_retention_capacity(limits) is Some(start) &&
    local_import_retention_capacity({
      max_rows: next_rows.to_int(),
      values: {
        ..limits.values,
        max_nodes: next_nodes.to_int(),
        max_text_bytes: next_text.to_int(),
      },
      // Every parser node, text byte and provisional reference is bounded by
      // this complete UTF-8 row. These are funding extents only; append still
      // receives all original parser, wire and cumulative admission limits.
      wire: {
        ..limits.wire,
        max_bytes: Int64::min(limits.wire.max_bytes.to_int64(), wire_bytes).to_int(),
        max_nodes: Int64::min(limits.wire.max_nodes.to_int64(), wire_bytes).to_int(),
      },
      row: {
        ..limits.row,
        max_bytes: Int64::max(
          1L,
          Int64::min(limits.row.max_bytes.to_int64(), wire_bytes),
        ).to_int(),
        max_nodes: Int64::min(limits.row.max_nodes.to_int64(), wire_bytes).to_int(),
        max_text_bytes: Int64::min(
          limits.row.max_text_bytes.to_int64(),
          wire_bytes,
        ).to_int(),
      },
      max_batch_bytes: Int64::max(
        1L,
        Int64::min(limits.max_batch_bytes.to_int64(), wire_bytes),
      ).to_int(),
    })
    is Some(quoted) &&
    quoted >= start else {
    return None
  }
  Some((next_rows, next_nodes, next_text, quoted - start))
}

///|
/// Same retained import prefix, with only the typed row construction scratch.
/// The independent transfer debit is still the original encoded row length.
pub fn local_import_next_typed_retention_extent(
  limits : LocalImportLimits,
  rows : Int64,
  nodes : Int64,
  text : Int64,
  row_nodes : Int64,
  row_text : Int64,
  scratch : Int64,
) -> (Int64, Int64, Int64, Int64)? {
  guard local_import_next_copy_counts(
      limits, rows, nodes, text, row_nodes, row_text,
    )
    is Some((next_rows, next_nodes, next_text)) else {
    return None
  }
  let total = @preparation_counts.checked_nonnegative_add_product_value(
    local_import_prefix_capacity(next_rows, next_nodes, next_text),
    scratch,
    1L,
  )
  guard total >= 0L else { return None }
  Some((next_rows, next_nodes, next_text, total))
}

///|
/// Split the original import quote above its empty baseline. The copied
/// prefix survives append; the synchronous decoder workspace does not.
pub fn local_import_next_copy_extent(
  limits : LocalImportLimits,
  rows : Int64,
  nodes : Int64,
  text : Int64,
  wire_bytes : Int64,
  pending_value_nodes~ : Int64? = None,
  pending_value_text~ : Int64? = None,
) -> (Int64, Int64, Int64, Int64, Int64)? {
  guard local_import_next_retention_extent(
      limits,
      rows,
      nodes,
      text,
      wire_bytes,
      pending_value_nodes~,
      pending_value_text~,
    )
    is Some((next_rows, next_nodes, next_text, total)) else {
    return None
  }
  let retained = local_import_prefix_capacity(next_rows, next_nodes, next_text)
  guard total >= retained else { return None }
  Some((next_rows, next_nodes, next_text, retained, total - retained))
}

///|
/// Per-port growth counters and the before-decode closure are allocated only
/// for the certified materializing route. The original importer limits remain
/// the semantic admission policy.
pub fn local_materializing_import_start_capacity(
  limits : LocalImportLimits,
) -> Int64? {
  local_import_start_retention_capacity(limits).bind(start => {
    @execution.preparation_representation_cost({
      record_headers: 9L,
      reference_slots: 12L,
      scalar_words: 12L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).bind(controls => {
      @execution.checked_preparation_add_product(start, controls, 1L)
    })
  })
}

///|
/// Keep the depth and column workspace. The same Task funds row/column
/// authority before the first push, each actual reference before retention,
/// and file and batch bytes before emission. Keep admission limits intact.
pub fn local_materializing_export_start_capacity(
  limits : LocalExportLimits,
) -> Int64? {
  guard local_export_retention_capacity(limits) is Some(_) else { return None }
  local_export_retention_capacity({
    ..limits,
    values: { ..limits.values, max_nodes: 0, },
    wire: { ..limits.wire, max_bytes: 0, },
    max_batch_bytes: 1,
  }).bind(start => {
    @execution.preparation_representation_cost({
      // Two additional funding closures and the retained/scratch counters.
      record_headers: 18L,
      reference_slots: 60L,
      scalar_words: 18L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).bind(controls => {
      @execution.checked_preparation_add_product(start, controls, 1L)
    })
  })
}
