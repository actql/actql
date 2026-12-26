///|
/// Private canonical encoding work owned by a still-unpublished admitted
/// input. Finishing it supplies measured data, not observation authority.
priv enum CapturedRelationWireFoldState {
  Folding
  ClosedFold
  StoppedFold
}

///|
priv struct CapturedRelationWireFold {
  order : RowWireOrder
  keys : Array[@encode.PreparedOrderedAsciiKey?]?
  limits : RowWireLimits
  writer : @encode.Writer
  prefix_bytes : Int32
  prefix_nodes : Int32
  mut rows : Int32
  mut extra_steps : Int64
  mut state : CapturedRelationWireFoldState
}

///|
priv struct CapturedRelationWireFacts {
  logical : LogicalRelationIdentity
  limits : RowWireLimits
  physical_bytes : Int32
  physical_nodes : Int32
  physical_depth : Int32
  steps : Int64
}

///|
fn start_captured_relation_wire_fold(
  names : Array[String],
  limits : RowWireLimits,
  key_workspace~ : Int64,
) -> Result[CapturedRelationWireFold, RowWireIssue] {
  if !row_wire_valid_limits(limits) {
    return Err(InvalidLimits)
  }
  let width = names.length()
  if width > limits.max_columns || width > limits.max_order_work {
    return Err(OrderLimit)
  }
  let order = match
    prepare_row_wire_order(
      names,
      limits.max_columns,
      limits.max_order_work - width,
    ) {
    Ok(order) => order
    Err(issue) => return Err(issue)
  }
  try {
    let writer = @encode.hashing_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "sort")
    @encode.string_value(writer, "relation")
    @encode.ordered_key(writer, "value")
    let (prefix_bytes, prefix_nodes, _) = @encode.writer_progress(writer)
    @encode.begin_array(writer)
    Ok({
      order,
      keys: if key_workspace > 0L &&
        fold_key_workspace(width) is Some(cost) &&
        cost <= key_workspace {
        Some(
          order.columns.map(pair => @encode.prepare_ordered_ascii_key(pair.0)),
        )
      } else {
        None
      },
      limits,
      writer,
      prefix_bytes,
      prefix_nodes,
      rows: 0,
      extra_steps: 0L,
      state: Folding,
    })
  } catch {
    issue => Err(Encoding(issue))
  }
}

///|
/// Use only spare prepaid index space. Bound the array, option, key and
/// fragment per column and both temporary concatenations (64 + 4 units).
fn fold_key_workspace(width : Int32) -> Int64? {
  let n = width.to_int64()
  preparation_representation_cost({
    record_headers: 10L + 4L * n,
    reference_slots: 10L + 6L * n,
    scalar_words: 10L + 3L * n,
    owned_utf16_units: (n + 2L) * 68L,
    owned_wire_bytes: 0L,
  })
}

///|
fn append_captured_relation_wire_fold(
  fold : CapturedRelationWireFold,
  row : ArrayView[@admitted.Value],
  current~ : (() -> Bool)? = None,
) -> Bool {
  if !(fold.state is Folding) {
    return false
  }
  if row.length() != fold.order.columns.length() {
    cancel_captured_relation_wire_fold(fold)
    return false
  }
  try {
    @encode.begin_ordered_object(fold.writer)
    // The caller already fenced entry to this row. Include its ordinary
    // fixed frames before checking again across additional string frames.
    let mut work_since_check = 3 * row.length() + 2
    let mut extra_steps = 0
    for i, (name, column) in fold.order.columns {
      let cell = row[column]
      // Scalar leaves cannot invoke a reference verifier. Long text uses
      // the same bounded string emitter as the original identity scan.
      if !foldable_captured_wire_value(cell) {
        cancel_captured_relation_wire_fold(fold)
        return false
      }
      if fold.keys is Some(keys) && keys[i] is Some(key) {
        @encode.ordered_prepared_ascii_key(fold.writer, key)
      } else {
        @encode.ordered_key(fold.writer, name)
      }
      let cell_wire = identity_scan_emit(capture(cell), fold.writer)
      while !advance_identity_wire(cell_wire) {
        extra_steps += 1
        work_since_check += 1
        if work_since_check >= IDENTITY_SCAN_MAX_STEPS_PER_TURN {
          guard current is Some(available) else {
            cancel_identity_wire(cell_wire)
            cancel_captured_relation_wire_fold(fold)
            return false
          }
          if !available() || !(fold.state is Folding) {
            cancel_identity_wire(cell_wire)
            cancel_captured_relation_wire_fold(fold)
            fold.state = StoppedFold
            return false
          }
          work_since_check = 0
        }
      }
    }
    @encode.end_object(fold.writer)
    if extra_steps != 0 {
      fold.extra_steps += extra_steps.to_int64()
    }
    fold.rows += 1
    true
  } catch {
    _ => {
      cancel_captured_relation_wire_fold(fold)
      false
    }
  }
}

///|
fn foldable_captured_wire_value(cell : @admitted.Value) -> Bool {
  match cell {
    @admitted.Null
    | @admitted.Boolean(_)
    | @admitted.Number(_)
    | @admitted.Signed64(_)
    | @admitted.Text(_)
    | @admitted.Date(_)
    | @admitted.Timestamp(_) => true
    @admitted.Decimal(decimal) => decimal.coefficient.length() <= 64
    _ => false
  }
}

///|
fn cancel_captured_relation_wire_fold(fold : CapturedRelationWireFold) -> Unit {
  fold.state = ClosedFold
  @encode.cancel_writer(fold.writer)
}

///|
fn finish_captured_relation_wire_fold(
  fold : CapturedRelationWireFold,
) -> Result[CapturedRelationWireFacts, RowWireIssue] {
  if !(fold.state is Folding) {
    return Err(InvalidLayout)
  }
  fold.state = ClosedFold
  try {
    @encode.end_array(fold.writer)
    let (bytes, nodes, depth) = @encode.writer_progress(fold.writer)
    @encode.end_object(fold.writer)
    let (logical_hash, logical_bytes, logical_nodes, _) = @encode.finish_hash_metrics(
      fold.writer,
    )
    Ok({
      logical: {
        cid: "sha256:" + logical_hash,
        bytes: logical_bytes,
        nodes: logical_nodes,
        rows: fold.rows,
      },
      limits: fold.limits,
      physical_bytes: bytes - fold.prefix_bytes,
      physical_nodes: nodes - fold.prefix_nodes,
      physical_depth: depth - 1,
      // A scalar takes BeginColumn, BeginCell and its first EmitCell.
      // Charge every resumed text frame and the original name and row work.
      steps: fold.rows.to_int64() *
      (3L * fold.order.columns.length().to_int64() + 2L) +
      (if fold.rows == 0 { 0L } else { fold.order.columns.length().to_int64() }) +
      fold.extra_steps +
      1L,
    })
  } catch {
    issue => {
      cancel_captured_relation_wire_fold(fold)
      Err(Encoding(issue))
    }
  }
}

///|
fn CapturedRelationWireFacts::same_limits(
  facts : CapturedRelationWireFacts,
  limits : RowWireLimits,
) -> Bool {
  let original = facts.limits
  original.max_columns == limits.max_columns &&
  original.max_order_work == limits.max_order_work &&
  original.max_bytes == limits.max_bytes &&
  original.max_nodes == limits.max_nodes &&
  original.max_depth == limits.max_depth
}

///|
/// Bounded ordered row emission and one hash sink. One text cursor can
/// borrow its admitted string across chunks, without retaining another copy.
pub fn captured_input_wire_fold_workspace(width : Int32) -> Int64? {
  guard width >= 0 &&
    width <= 2147483643 &&
    @encode.hash_writer_live_key_inventory(width + 4, 4) is Some(writer) &&
    @shape.collection_construction_extent({
      records: width.to_int64() + 7L,
      record_references: width.to_int64() + 19L,
      record_words: width.to_int64() + 15L,
      reference_arrays: 4L,
      reference_items: 4L * width.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(order) else {
    return None
  }
  preparation_representation_cost({
    record_headers: order.record_headers + writer.record_headers,
    reference_slots: order.reference_slots + writer.reference_slots,
    scalar_words: order.scalar_words + writer.scalar_words,
    owned_utf16_units: writer.owned_utf16_units,
    owned_wire_bytes: writer.owned_wire_bytes,
  })
}
