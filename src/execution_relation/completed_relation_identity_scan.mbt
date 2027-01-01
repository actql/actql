///|
priv enum RelationIdentityPhase {
  BeginRow
  PrepareReferenceColumns
  BeginColumn
  MeasureName(SteppedValueMeasure, Int32)
  BeginCell(Value)
  EmitKey(Value, @encode.OrderedKeyEmitCursor)
  EmitCell(Value, IdentityWireCursor, @encode.WriterValueExtent)
  EmitReference(Value, @admitted.WireEmitCursor, @encode.WriterValueExtent)
  AdmitReference(
    Value,
    @admitted.WireEmitCursor,
    @encode.WriterValueExtent,
    String,
    Int32,
  )
  Done
}

///|
/// Identify the exact completed Relation without retaining a row-sized JSON
/// value or draining nested values within one advance. This owns the existing
/// export and receipt machinery, not a second identity or completion format.
struct CompletedRelationIdentityScan {
  mut stream : CompletedOutputExport?
  mut preparation : CompletedOutputExportPreparation?
  workspace : RowWorkspace
  max_work : Int32
  mut work : Int32
  mut mirror_started : Bool
  mut measured_names : Array[Int32]
  mut column : Int32
  mut phase : RelationIdentityPhase
  mut advancing : Bool
  mut closed : Bool
  mut fragment_peak : Int32
  mut retained_body : Array[String]?
  mut retained_body_units : Int64
  mut completed_body : String?
  mut body_receipt : CompletedRelationExportReceipt?
}

///|
priv enum IdentityWireCursor {
  CapturedWire(@admitted.WireEmitCursor)
  TextWire(@encode.StringEmitCursor)
  ScalarWire(Value, @encode.Writer)
}

///|
// The three writers and fixed-width metadata coexist with the one live value
// traversal. Keep this structural count shared by the quote and reservation;
// value-node admission is a different dimension from these container slots.
fn identity_scan_fixed_workspace_slots(
  width : Int32,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
) -> Int32? {
  guard checked_row_slots_add(payload_wire.max_nodes, logical_wire.max_nodes)
    is Some(writer_slots) &&
    checked_row_slots_add(writer_slots, payload_wire.max_nodes)
    is Some(writer_slots) &&
    width >= 0 &&
    width <= (2147483647 - writer_slots) / 8 else {
    return None
  }
  Some(writer_slots + width * 8)
}

///|
/// Structural slots for this original table's identity scan. Immutable
/// metadata only: this neither observes current nor allocates or funds a scan.
/// Actual per-transition backing still uses its construction-capacity quote.
pub fn completed_relation_identity_scan_workspace_slots(
  source : CompletedOutput,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
) -> Int32? {
  guard source.table is Some(table) &&
    identity_scan_fixed_workspace_slots(
      IndexedRows::column_count(table),
      payload_wire,
      logical_wire,
    )
    is Some(fixed) &&
    completed_output_export_workspace_slots(
      values,
      if payload_wire.max_depth >= logical_wire.max_depth {
        payload_wire
      } else {
        logical_wire
      },
    )
    is Some(traversal) else {
    return None
  }
  checked_row_slots_add(fixed, traversal)
}

///|
pub fn start_completed_relation_identity_scan(
  source : CompletedOutput,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_work : Int32,
  max_workspace_slots : Int32,
  incremental_metadata~ : Bool = false,
  retain_body~ : Bool = false,
  source_input~ : SuppliedRelationRead? = None,
  producer_input~ : ProducerRead? = None,
) -> Result[CompletedRelationIdentityScan, CompletedExportIssue] {
  start_completed_relation_identity_scan_owned(
    source,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_work,
    max_workspace_slots,
    incremental_metadata,
    retain_body,
    source_input,
    producer_input,
    None,
  )
}

///|
/// Hash the same receiving view that SERIALIZE measures and encodes.
pub fn SerializationInputRead::identity_scan(
  self : Self,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_work : Int32,
  max_workspace_slots : Int32,
) -> Result[CompletedRelationIdentityScan, CompletedExportIssue] {
  if !self.available() {
    return Err(Unavailable)
  }
  guard self.rows is Some(view) else { return Err(NotCellRepresentation) }
  if self.producer is None &&
    !admitted_relation_output_target(
      @lower.sequence_owner(self.output.completion.sequence),
      self.output.target,
    ) {
    return Err(InvalidTarget)
  }
  start_completed_relation_identity_scan_owned(
    self.output,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_work,
    max_workspace_slots,
    false,
    false,
    None,
    None,
    Some(view),
  )
}

///|
fn start_completed_relation_identity_scan_owned(
  source : CompletedOutput,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_work : Int32,
  max_workspace_slots : Int32,
  incremental_metadata : Bool,
  retain_body : Bool,
  source_input : SuppliedRelationRead?,
  producer_input : ProducerRead?,
  checked_view : CompletedExportRows?,
) -> Result[CompletedRelationIdentityScan, CompletedExportIssue] {
  if !completed_output_available(source) {
    return Err(Unavailable)
  }
  guard source.table is Some(table) else { return Err(NotCellRepresentation) }
  if source_input is Some(read) &&
    !completed_source_input_matches_read(source, read) {
    return Err(Unavailable)
  }
  if producer_input is Some(read) &&
    (
      source_input is Some(_) ||
      read.bound.projection is Some(_) ||
      !producer_read_matches_completed_output(read, source)
    ) {
    return Err(Unavailable)
  }
  if max_work < 0 || max_workspace_slots < 0 {
    return Err(Admission(InvalidCaptureLimits))
  }
  if !row_wire_valid_limits(payload_wire) ||
    !row_wire_valid_limits(logical_wire) {
    return Err(Wire(InvalidLimits))
  }
  let width = checked_view
    .map(view => view.names.length())
    .unwrap_or(IndexedRows::column_count(table))
  let workspace = row_workspace(max_workspace_slots)
  // Reserve metadata and a conservative envelope for the three writers'
  // open key/frame storage before creating them. Traversal frames reserve
  // incrementally from the remaining allowance. No payload copy is retained.
  guard identity_scan_fixed_workspace_slots(width, payload_wire, logical_wire)
    is Some(fixed_slots) &&
    reserve_slots(workspace, fixed_slots) else {
    return Err(Admission(CaptureLimit))
  }
  let prepared = if source_input is Some(_) ||
    producer_input is Some(_) ||
    checked_view is Some(_) {
    guard completed_export_preparation_workspace_slots(payload_wire.max_columns)
      is Some(slots) else {
      return Err(Wire(InvalidLimits))
    }
    // Source admission measured the exact rows, including absent cells and
    // nested values. Reuse that bound for export admission and its reference index.
    let export_values = match source_input {
      None => values
      Some(read) =>
        {
          ..values,
          max_nodes: Int32::min(
            values.max_nodes,
            supplied_relation_read_capture_usage(read).nodes,
          ),
        }
    }
    start_completed_export_rows_metadata(
      source,
      match producer_input {
        None =>
          checked_view.unwrap_or_else(() => completed_output_export_rows(source))
        Some(read) =>
          {
            // The exact immutable receiving view, including Presence, retains
            // the same source table and row occurrences. It is no completed
            // Step and creates neither another admission nor a row copy.
            // Source binding has no projection aliases: preparation resolved
            // each receiving name against this exact physical spelling.
            table,
            schema: read.schema,
            names: Array::makei(@schema.field_count(read.schema), index => {
              RelationRows::field_names(table)[read.columns[index]]
            }),
            columns: Some(read.columns),
            rows: None,
          }
      },
      max_rows,
      export_values,
      payload_wire,
      Some(logical_wire),
      Some(schema_limits),
      Int32::max(1, payload_wire.max_bytes),
      slots,
    )
  } else {
    start_completed_export(
      source,
      None,
      max_rows,
      values,
      payload_wire,
      Some(logical_wire),
      Some(schema_limits),
      Int32::max(1, payload_wire.max_bytes),
    )
  }
  let preparation = match prepared {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let stream = if incremental_metadata {
    None
  } else {
    match drain_completed_export_preparation(preparation) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok({
    stream,
    preparation: if incremental_metadata {
      Some(preparation)
    } else {
      None
    },
    workspace,
    max_work,
    work: 0,
    mirror_started: false,
    measured_names: [],
    column: 0,
    phase: BeginRow,
    advancing: false,
    closed: false,
    fragment_peak: 0,
    retained_body: if retain_body {
      Some(["{\"sort\":\"relation\",\"value\":"])
    } else {
      None
    },
    retained_body_units: if retain_body {
      27L
    } else {
      0L
    },
    completed_body: None,
    body_receipt: None,
  })
}

///|
fn identity_scan_cell(value : CompletedRelationIdentityScan) -> Value {
  let stream = value.stream.unwrap()
  let column = stream.order.columns[value.column].1
  IndexedRows::read_cell(stream.rows, stream.row, column)
}

///|
fn identity_scan_emit(
  cell : Value,
  writer : @encode.Writer,
) -> IdentityWireCursor raise @encode.EncodeFailure {
  match cell {
    Captured(value) => CapturedWire(@admitted.start_wire_emit(value, writer))
    Text(text) if text.length() > 64 =>
      TextWire(@encode.start_string_value(writer, text))
    scalar => ScalarWire(scalar, writer)
  }
}

///|
fn advance_identity_wire(
  cursor : IdentityWireCursor,
) -> Bool raise @encode.EncodeFailure {
  match cursor {
    CapturedWire(cursor) => @admitted.advance_wire_emit(cursor)
    TextWire(cursor) => @encode.advance_string_value(cursor)
    ScalarWire(cell, writer) => {
      emit_runtime_value(cell, writer)
      true
    }
  }
}

///|
fn cancel_identity_wire(cursor : IdentityWireCursor) -> Unit {
  match cursor {
    CapturedWire(cursor) => @admitted.cancel_wire_emit(cursor)
    TextWire(cursor) => @encode.cancel_string_value(cursor)
    ScalarWire(_, _) => ()
  }
}

///|
/// Poison only this unfinished export. The completed input remains owned by
/// its producer, including when identity or cancellation fails.
pub fn cancel_completed_relation_identity_scan(
  value : CompletedRelationIdentityScan,
) -> Bool {
  if value.advancing {
    return false
  }
  if value.retained_body is Some(parts) {
    parts.clear()
  }
  value.retained_body = None
  value.completed_body = None
  value.body_receipt = None
  value.retained_body_units = 0L
  value.measured_names = []
  if value.closed {
    return false
  }
  match value.phase {
    MeasureName(cursor, _) => clear_stepped_measure(cursor)
    EmitCell(_, cursor, _) => cancel_identity_wire(cursor)
    AdmitReference(_, cursor, _, _, _) | EmitReference(_, cursor, _) =>
      @admitted.cancel_wire_emit(cursor)
    EmitKey(_, cursor) => @encode.cancel_ordered_key(cursor)
    BeginRow | PrepareReferenceColumns | BeginColumn | BeginCell(_) | Done => ()
  }
  if value.preparation is Some(preparation) {
    cancel_completed_output_export_preparation(preparation) |> ignore
    value.preparation = None
  }
  if value.stream is Some(stream) {
    cancel_completed_output_export(stream)
  }
  release_slots(value.workspace, value.workspace.live)
  value.closed = true
  true
}

///|
fn advance_identity_scan_frame(
  value : CompletedRelationIdentityScan,
  observed_source : CompletedOutput,
) -> Result[Unit, CompletedExportIssue] {
  if value.preparation is Some(preparation) {
    match
      advance_completed_export_metadata_owned(
        preparation,
        1,
        Some(observed_source),
      ) {
      Err(issue) => return Err(issue)
      Ok((done, _)) =>
        if done {
          match
            finish_completed_export_metadata_owned(
              preparation,
              Some(observed_source),
            ) {
            Err(issue) => return Err(issue)
            Ok(stream) => {
              value.stream = Some(stream)
              value.preparation = None
            }
          }
        }
    }
    return Ok(())
  }
  let stream = value.stream.unwrap()
  try {
    if !value.mirror_started {
      guard stream.logical_writer is Some(logical) else { return Err(Closed) }
      @encode.start_streaming_array_hash_mirror(stream.writer, logical)
      if value.retained_body is None {
        @encode.keep_buffered_hash_only(stream.writer)
      }
      value.mirror_started = true
    }
    match value.phase {
      BeginRow => {
        if stream.row == IndexedRows::row_count(stream.rows) {
          @encode.end_streaming_array_hash_mirror(stream.writer)
          value.phase = Done
          return Ok(())
        }
        if IndexedRows::row_width(stream.rows, stream.row) !=
          IndexedRows::column_count(stream.rows) {
          return Err(Wire(InvalidLayout))
        }
        if !charge_node(stream.budget, 1) {
          return Err(Admission(CaptureLimit))
        }
        @encode.begin_ordered_object(stream.writer)
        value.column = 0
        if stream.references is Some(references) {
          if !reserve_slots(references.workspace, 1) {
            return Err(Admission(CaptureLimit))
          }
          references.rows.push([])
          value.phase = PrepareReferenceColumns
        } else {
          value.phase = BeginColumn
        }
      }
      PrepareReferenceColumns => {
        let references = stream.references.unwrap()
        let row = references.rows[stream.row]
        if row.length() == IndexedRows::column_count(stream.rows) {
          value.phase = BeginColumn
        } else {
          if !reserve_slots(references.workspace, 1) {
            return Err(Admission(CaptureLimit))
          }
          row.push([])
        }
      }
      BeginColumn => {
        if value.column == stream.order.columns.length() {
          @encode.end_object(stream.writer)
          stream.row += 1
          value.phase = BeginRow
          return Ok(())
        }
        let name = stream.order.columns[value.column].0
        if !reserve_slots(value.workspace, 1) {
          return Err(Admission(CaptureLimit))
        }
        if value.measured_names.get(value.column) is Some(bytes) {
          let budget = stream.budget
          if bytes > budget.limits.max_text_bytes - budget.text ||
            bytes > remaining_value_work(budget) {
            return Err(Admission(CaptureLimit))
          }
          budget.text += bytes
          budget.work += bytes
          budget.storage_text += bytes
          release_slots(value.workspace, 1)
          if !start_identity_cell_admission(value, stream) {
            return Err(Admission(CaptureLimit))
          }
        } else {
          value.phase = MeasureName(
            {
              frames: [SteppedTextNext(name, 0)],
              workspace: value.workspace,
              workspace_failed: false,
              reference_unavailable: false,
            },
            stream.budget.text,
          )
        }
      }
      MeasureName(cursor, initial_text) =>
        match advance_stepped_measure_result(cursor, stream.budget) {
          SteppedMeasureContinue => ()
          SteppedMeasureLimit | SteppedMeasureWorkspaceLimit =>
            return Err(Admission(CaptureLimit))
          SteppedMeasureComplete => {
            clear_stepped_measure(cursor)
            value.measured_names.push(stream.budget.text - initial_text)
            if !start_identity_cell_admission(value, stream) {
              return Err(Admission(CaptureLimit))
            }
          }
        }
      BeginCell(cell) => {
        if cell is Text(text) &&
          text.length() > 64 &&
          !(charge_node(
            stream.budget,
            2,
            storage=Some(estimated_text_storage_bytes(text.length())),
          ) &&
          charge_identity_text_start(stream.budget, text)) {
          return Err(Admission(CaptureLimit))
        }
        let name = stream.order.columns[value.column].0
        if name.length() > 64 {
          if !reserve_slots(value.workspace, 1) {
            return Err(Admission(CaptureLimit))
          }
          value.phase = EmitKey(
            cell,
            @encode.start_ordered_key(stream.writer, name),
          )
        } else {
          @encode.ordered_key(stream.writer, name)
          start_identity_cell_output(value, stream, cell)
        }
      }
      EmitKey(cell, cursor) =>
        if @encode.advance_ordered_key(cursor) {
          release_slots(value.workspace, 1)
          start_identity_cell_output(value, stream, cell)
        }
      EmitCell(cell, cursor, start) => {
        match cursor {
          CapturedWire(captured) =>
            if !charge_identity_wire_admission(
                value, stream, cell, captured, start,
              ) {
              return Err(Admission(CaptureLimit))
            } else if value.phase is AdmitReference(_, _, _, _, _) {
              return Ok(())
            }
          ScalarWire(scalar, _) =>
            if !charge_identity_scalar(stream.budget, scalar) {
              return Err(Admission(CaptureLimit))
            }
          TextWire(text) => {
            let (source, position) = @encode.string_emit_position(text)
            if charge_stepped_measure_text(source, position, stream.budget)
              is None {
              return Err(Admission(CaptureLimit))
            }
          }
        }
        if advance_identity_cell_output(value, stream, cell, cursor, start)
          is Some(issue) {
          return Err(issue)
        }
      }
      AdmitReference(cell, cursor, start, wire, position) => {
        guard charge_stepped_measure_text(wire, position, stream.budget)
          is Some(next) else {
          return Err(Admission(CaptureLimit))
        }
        if next == wire.length() {
          value.phase = EmitReference(cell, cursor, start)
        } else {
          value.phase = AdmitReference(cell, cursor, start, wire, next)
        }
      }
      EmitReference(cell, cursor, start) => {
        let emitter = CapturedWire(cursor)
        value.phase = EmitCell(cell, emitter, start)
        if advance_identity_cell_output(value, stream, cell, emitter, start)
          is Some(issue) {
          return Err(issue)
        }
      }
      Done => ()
    }
    // Retention selects these SAME emitted bytes, not another traversal/hash.
    // The caller's next construction quote includes their aggregate backing
    // before this bounded advance. No unfinished body is exposed.
    let fragment = @encode.drain_hash_output(stream.writer)
    value.fragment_peak = Int32::max(value.fragment_peak, fragment.length())
    if value.retained_body is Some(parts) && !fragment.is_empty() {
      value.retained_body_units += fragment.length().to_int64()
      parts.push(fragment)
    }
    Ok(())
  } catch {
    issue => Err(Wire(Encoding(issue)))
  }
}

///|
fn start_identity_cell_admission(
  value : CompletedRelationIdentityScan,
  stream : CompletedOutputExport,
) -> Bool {
  let column = stream.order.columns[value.column].1
  if !IndexedRows::cell_present(stream.rows, stream.row, column) {
    if !charge_node(stream.budget, 2) {
      return false
    }
    value.column += 1
    value.phase = BeginColumn
    return true
  }
  value.phase = BeginCell(identity_scan_cell(value))
  true
}

///|
fn start_identity_cell_output(
  scan : CompletedRelationIdentityScan,
  stream : CompletedOutputExport,
  cell : Value,
) -> Unit raise @encode.EncodeFailure {
  let start = @encode.start_writer_value_extent(stream.writer)
  let cursor = identity_scan_emit(cell, stream.writer)
  scan.phase = EmitCell(cell, cursor, start)
}

///|
fn charge_identity_text_start(budget : ValueBudget, text : String) -> Bool {
  let available = Int32::min(
    budget.limits.max_text_bytes - budget.text,
    remaining_value_work(budget),
  )
  text.length() <= available
}

///|
fn charge_identity_scalar(budget : ValueBudget, value : Value) -> Bool {
  charge_node(
    budget,
    2,
    storage=Some(estimated_runtime_value_storage_bytes(value)),
  ) &&
  (match value {
    Text(text) => charge_text(budget, text, accounted=true)
    _ => true
  })
}

///|
fn charge_identity_wire_admission(
  scan : CompletedRelationIdentityScan,
  stream : CompletedOutputExport,
  cell : Value,
  cursor : @admitted.WireEmitCursor,
  start : @encode.WriterValueExtent,
) -> Bool {
  let budget = stream.budget
  match @admitted.wire_emit_next_admission(cursor) {
    @admitted.AdmitValue(value, depth) =>
      match charge_stepped_admitted_value(budget, value, depth) {
        MeasureAdmittedText(text) => charge_identity_text_start(budget, text)
        MeasureReferenceText(text) => {
          if !charge_identity_text_start(budget, text) {
            return false
          }
          scan.phase = AdmitReference(cell, cursor, start, text, 0)
          true
        }
        AdmittedMeasureLimit | AdmittedReferenceUnavailable => false
        MeasuredAdmittedValue
        | DescendAdmittedJson(_)
        | DescendAdmittedArray(_)
        | DescendAdmittedObject(_) => true
      }
    @admitted.AdmitKey(name) => {
      budget.storage_bytes += estimated_text_storage_bytes(name.length())
      if name.length() > 64 {
        charge_identity_text_start(budget, name)
      } else {
        charge_text(budget, name, accounted=true)
      }
    }
    @admitted.AdmitTextChunk(text, position) =>
      charge_stepped_measure_text(text, position, budget) is Some(_)
    @admitted.AdmitElement | @admitted.NoAdmission => true
  }
}

///|
fn advance_identity_cell_output(
  value : CompletedRelationIdentityScan,
  stream : CompletedOutputExport,
  cell : Value,
  cursor : IdentityWireCursor,
  start : @encode.WriterValueExtent,
) -> CompletedExportIssue? raise @encode.EncodeFailure {
  if stream.references is Some(references) &&
    cursor is CapturedWire(captured) &&
    @admitted.wire_emit_next_reference(captured) is Some(reference) {
    if !@admitted.reference_available(reference) ||
      stream.source is None ||
      references.revoked ||
      !reserve_slots(references.workspace, 1) {
      return Some(Admission(InvalidCheckedRow))
    }
    let column = stream.order.columns[value.column].1
    references.rows[stream.row][column].push(Some(reference))
  }
  if advance_identity_wire(cursor) {
    let (bytes, nodes, depth) = @encode.finish_writer_value_extent(
      stream.writer,
      start,
    )
    if bytes > stream.measurement_max_bytes ||
      nodes > stream.measurement_max_nodes ||
      depth > stream.measurement_max_depth {
      raise @encode.OutputLimit
    }
    let column = value.column
    if bytes > 2147483647 - stream.column_bytes[column] ||
      nodes > 2147483647 - stream.column_nodes[column] {
      return Some(Admission(CaptureLimit))
    }
    stream.column_rows[column] += 1
    stream.column_bytes[column] += bytes
    stream.column_nodes[column] += nodes
    stream.column_max_value_bytes[column] = Int32::max(
      stream.column_max_value_bytes[column],
      bytes,
    )
    stream.column_admitted_depths[column] = Int32::max(
      stream.column_admitted_depths[column],
      depth,
    )
    if cell is Null || cell is Captured(@admitted.Null) {
      stream.column_null_rows[column] += 1
    }
    value.column += 1
    value.phase = BeginColumn
  }
  None
}

///|
/// Return completion and work consumed in this call. Nested measurement and
/// emission frames are included in the same quantum, not hidden in one row.
pub fn advance_completed_relation_identity_scan(
  value : CompletedRelationIdentityScan,
  quantum : Int32,
  construction_capacity~ : ExecutionCapacity? = None,
) -> Result[(Bool, Int32), CompletedExportIssue] {
  // This entry still receives a legacy work quantum. A shared step can
  // replace up to four of those operations. Funded slices already pass steps.
  let steps = if quantum > 0 { Int32::max(1, quantum / 4) } else { quantum }
  advance_completed_relation_identity_scan_owned(
    value, steps, construction_capacity, false,
  )
}

///|
/// Advance a slice previously funded by the owning captured Source. A
/// retained body's additional fragments stay within the original quote.
pub fn advance_completed_relation_identity_scan_funded_slice(
  value : CompletedRelationIdentityScan,
  quantum : Int32,
) -> Result[(Bool, Int32), CompletedExportIssue] {
  let held = if quantum > 1 && value.preparation is Some(_) {
    // Reconstruct the same funded slice. Every later transition still
    // checks its exact one-step inventory before construction.
    guard !value.closed &&
      !value.advancing &&
      identity_scan_next_capacity(value, fund_wire=true) is Some(capacity) else {
      return Err(Closed)
    }
    Some(capacity)
  } else {
    None
  }
  advance_completed_relation_identity_scan_owned(value, quantum, held, true)
}

///|
fn advance_completed_relation_identity_scan_owned(
  value : CompletedRelationIdentityScan,
  quantum : Int32,
  construction_capacity : ExecutionCapacity?,
  bounded_body : Bool,
) -> Result[(Bool, Int32), CompletedExportIssue] {
  if value.closed || value.advancing || quantum <= 0 {
    return Err(Closed)
  }
  let source = match (value.preparation, value.stream) {
    (Some(preparation), _) => preparation.source
    (None, Some(stream)) => stream.source
    _ => None
  }
  value.advancing = true
  guard source is Some(source) && completed_output_available(source) else {
    value.advancing = false
    cancel_completed_relation_identity_scan(value) |> ignore
    return Err(Unavailable)
  }
  let body_units = value.retained_body_units
  let body_parts = match value.retained_body {
    Some(parts) => parts.length()
    None => 0
  }
  let metadata_slice = bounded_body && construction_capacity is Some(_)
  let mut consumed = 0
  let mut issue : CompletedExportIssue? = None
  // Bound both entries by the maximum used when quoting a funded slice.
  let steps = Int32::min(quantum, IDENTITY_SCAN_MAX_STEPS_PER_TURN)
  while consumed < steps && !(value.phase is Done) {
    if value.work >= value.max_work {
      issue = Some(Admission(CaptureLimit))
      break
    }
    if bounded_body &&
      value.retained_body is Some(parts) &&
      (
        value.retained_body_units - body_units >= IDENTITY_BODY_SLICE_UNITS ||
        parts.length() - body_parts >= IDENTITY_BODY_SLICE_PARTS
      ) {
      break
    }
    // Stop before BeginRow: the caller must first try the captured fold
    // or quote the row stream. The first step already has its own quote.
    if metadata_slice && value.preparation is None {
      break
    }
    if (!bounded_body || consumed > 0) && construction_capacity is Some(held) {
      guard identity_scan_next_capacity(value) is Some(next) else {
        issue = Some(Closed)
        break
      }
      if execution_capacity_retained_bytes(next) >
        execution_capacity_retained_bytes(held) ||
        execution_capacity_execution_bytes(next) >
        execution_capacity_execution_bytes(held) {
        // Yield to the same caller BEFORE construction. These quantities
        // are a continuation boundary, never Resource authority.
        break
      }
    }
    value.work += 1
    consumed += 1
    match advance_identity_scan_frame(value, source) {
      Ok(_) => ()
      Err(failure) => {
        issue = Some(failure)
        break
      }
    }
  }
  value.advancing = false
  match issue {
    Some(failure) => {
      cancel_completed_relation_identity_scan(value) |> ignore
      Err(failure)
    }
    None => Ok((value.phase is Done, consumed))
  }
}

///|
/// Adopt canonical encoding done by the original input's ordered append. The
/// ordinary export metadata has already run. The exact attached input, live
/// completion, schema, aggregate value limits, separate wire limits and the
/// original scan's remaining work must still agree at this boundary.
pub fn completed_relation_identity_from_capture_fold(
  value : CompletedRelationIdentityScan,
  read : SuppliedRelationRead,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
) -> (LogicalRelationIdentity, RelationSchemaIdentity, Int64)? {
  guard !value.closed &&
    !value.advancing &&
    value.preparation is None &&
    value.phase is BeginRow &&
    value.retained_body is None &&
    !value.mirror_started &&
    value.stream is Some(stream) &&
    stream.row == 0 &&
    stream.references is None &&
    stream.source is Some(source) &&
    stream.schema is Some(schema) &&
    read.rows.wire_facts is Some(facts) &&
    facts.same_limits(payload_wire) &&
    facts.same_limits(logical_wire) &&
    facts.physical_bytes <= payload_wire.max_bytes &&
    facts.physical_nodes <= payload_wire.max_nodes &&
    facts.physical_depth <= payload_wire.max_depth &&
    facts.logical.rows == IndexedRows::row_count(stream.rows) &&
    facts.steps <= (value.max_work - value.work).to_int64() &&
    completed_source_input_matches_read(source, read) else {
    return None
  }
  let limits = stream.budget.limits
  let usage = captured_usage(read.rows)
  if limits.max_depth < 2 ||
    usage.nodes > limits.max_nodes ||
    usage.text_bytes > limits.max_text_bytes ||
    usage.work > limits.max_work {
    return None
  }
  // The supplied-input match above can reenter through the liveness port.
  // Keep the same source's original post-verifier availability observation.
  guard !value.closed && completed_output_available(source) else { return None }
  Some((facts.logical, schema, facts.steps))
}

///|
pub fn finish_completed_relation_identity_scan(
  value : CompletedRelationIdentityScan,
) -> Result[CompletedRelationExportReceipt, CompletedExportIssue] {
  if value.closed || value.advancing {
    return Err(Closed)
  }
  if !(value.phase is Done) {
    return Err(NotFinished)
  }
  let result = finish_completed_relation_export(value.stream.unwrap())
  let receipt = match result {
    Ok((receipt, tail)) => {
      if value.retained_body is Some(parts) {
        parts.push(tail)
        parts.push("}")
        value.completed_body = Some(parts.join(""))
        value.body_receipt = Some(receipt)
        parts.clear()
        value.retained_body = None
      }
      receipt
    }
    Err(issue) => {
      cancel_completed_relation_identity_scan(value) |> ignore
      return Err(issue)
    }
  }
  value.measured_names = []
  release_slots(value.workspace, value.workspace.live)
  value.closed = true
  Ok(receipt)
}

///|
/// Immutable identity of the exact started export, without a borrow of its
/// continuation, writers or rows.
struct CompletedRelationIdentityOriginal {
  identity : Ref[Bool]
}

///|
pub fn completed_relation_identity_scan_original(
  value : CompletedRelationIdentityScan,
) -> CompletedRelationIdentityOriginal? {
  value.stream.map(stream => { identity: stream.export_identity, })
}

///|
pub fn CompletedRelationIdentityOriginal::matches(
  original : Self,
  receipt : CompletedRelationExportReceipt,
) -> Bool {
  physical_equal(original.identity, receipt.rows.export_identity)
}

///|
/// The same completed scan/receipt's retained logical preimage. This is DATA,
/// not a current/access grant. No row admission, encoding or hash runs here.
pub fn completed_relation_identity_scan_body(
  value : CompletedRelationIdentityScan,
  receipt : CompletedRelationExportReceipt,
) -> String? {
  if value.closed &&
    value.phase is Done &&
    value.body_receipt is Some(original) &&
    physical_equal(original, receipt) {
    value.completed_body
  } else {
    None
  }
}

///|
/// Monotone work survives failure and cancellation; it is not rolled back
/// when an unfinished export is reclaimed.
pub fn completed_relation_identity_scan_work(
  value : CompletedRelationIdentityScan,
) -> Int64 {
  value.work.to_int64()
}

///|
/// Immutable receipt selected by this scan's optional completed body. The
/// typed original, not an equal export or a caller-provided CID, is returned.
pub fn completed_relation_identity_scan_body_receipt(
  value : CompletedRelationIdentityScan,
) -> CompletedRelationExportReceipt? {
  if value.closed && value.phase is Done && value.completed_body is Some(_) {
    value.body_receipt
  } else {
    None
  }
}

///|
/// After a trusted serialized Host has observed synchronous unwind, discard
/// this original scan's private encoder state. This retires no physical Source,
/// Store, reservation or other owner's task.
pub fn cancel_completed_relation_identity_scan_after_unwind(
  value : CompletedRelationIdentityScan,
) -> Unit {
  value.advancing = false
  if value.stream is Some(stream) {
    stream.reading = false
  }
  cancel_completed_relation_identity_scan(value) |> ignore
}

///|
/// Remaining bounded copy work before finishing the same complete body.
/// Its canonical scan has already emitted the fragments. Finishing copies
/// them into one String, with a fixed final hash/receipt and delimiter cost.
pub fn completed_relation_identity_scan_body_finish_work(
  value : CompletedRelationIdentityScan,
) -> Int32? {
  guard !value.closed &&
    !value.advancing &&
    value.phase is Done &&
    value.retained_body is Some(parts) else {
    return None
  }
  let work = 64L + 4L * value.retained_body_units + parts.length().to_int64()
  if work <= 2147483647L {
    Some(work.to_int())
  } else {
    None
  }
}
