///|
priv enum CompletedExportRowPhase {
  Begin
  PrepareReferenceColumns
  MeasureColumn
  MeasureShortName
  MeasureName(SteppedValueMeasure)
  MeasureCell(SteppedValueMeasure)
  MeasureNumber(Double)
  MeasureScalar(Int32, Bool)
  MeasureWire(SteppedRuntimeWire, @encode.Writer)
  BeginPayload
  BeginLogical
  EmitPhysicalColumn
  EmitLogicalColumn
  EmitKey(@encode.OrderedKeyEmitCursor, Bool)
  EmitNumber(Double, Bool)
  EmitCell(SteppedRuntimeWire, Bool)
  Complete
}

///|
let short_scalar_measurements : ReadOnlyArray[CompletedExportRowPhase] = [
  MeasureScalar(1, false),
  MeasureScalar(2, false),
  MeasureScalar(3, false),
  MeasureScalar(4, false),
  MeasureScalar(5, false),
  MeasureScalar(6, false),
  MeasureScalar(7, false),
]

///|
let null_scalar_measurement : CompletedExportRowPhase = MeasureScalar(4, true)

///|
/// One row borrows its immutable source until admission and both existing
/// canonical writers finish. Measurement precedes emission, preserving the
/// blocking export's ordered first-failure rules and logical value charges.
priv struct CompletedExportRowProgress {
  workspace : RowWorkspace
  mut column : Int32
  mut full_wire_bound : Int32
  mut phase : CompletedExportRowPhase
  mut closed : Bool
}

///|
pub(all) struct CompletedOutputExportAdvance {
  batch : String?
  complete : Bool
  steps : Int32
}

///|
/// Container entries for the wrapper, a possible wire handle and the two
/// continuation frames per permitted nested level, including a spare frame.
pub fn completed_output_export_workspace_slots(
  values : ValueLimits,
  wire : RowWireLimits,
) -> Int32? {
  let depth = Int32::max(values.max_depth, wire.max_depth)
  if values.max_depth < 0 || wire.max_depth < 0 {
    None
  } else {
    Some(completed_export_depth_workspace_slots(depth))
  }
}

///|
fn completed_export_depth_workspace_slots(depth : Int32) -> Int32 {
  Int64::min(2147483647L, 8L + 2L * depth.to_int64()).to_int()
}

///|
fn close_completed_export_row(cursor : CompletedExportRowProgress) -> Unit {
  if cursor.closed {
    return
  }
  match cursor.phase {
    MeasureName(measure) | MeasureCell(measure) =>
      clear_stepped_measure(measure)
    MeasureShortName | MeasureNumber(_) => release_slots(cursor.workspace, 1)
    MeasureWire(wire, writer) => {
      close_stepped_runtime_wire(wire)
      @encode.cancel_writer(writer)
    }
    EmitCell(wire, _) => close_stepped_runtime_wire(wire)
    EmitNumber(_, _) => release_slots(cursor.workspace, 2)
    EmitKey(key, _) => {
      @encode.cancel_ordered_key(key)
      release_slots(cursor.workspace, 1)
    }
    _ => ()
  }
  // This private workspace also retains a speculative key reservation if
  // creation failed before the successor phase was installed.
  release_slots(cursor.workspace, cursor.workspace.live)
  cursor.closed = true
}

///|
fn completed_export_progress_cell(
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
) -> Value {
  IndexedRows::read_cell(
    stream.rows,
    stream.row,
    stream.order.columns[cursor.column].1,
  )
}

///|
fn completed_export_progress_writer(
  stream : CompletedOutputExport,
  logical : Bool,
) -> @encode.Writer {
  if logical {
    stream.logical_writer.unwrap()
  } else {
    stream.writer
  }
}

///|
fn emit_export_number(
  writer : @encode.Writer,
  cursor : CompletedExportRowProgress,
  number : Double,
  logical : Bool,
) -> CompletedExportIssue? {
  @encode.number_value(writer, number) catch {
    issue => return Some(Wire(Encoding(issue)))
  }
  release_slots(cursor.workspace, 2)
  cursor.column += 1
  cursor.phase = if logical { EmitLogicalColumn } else { EmitPhysicalColumn }
  None
}

///|
fn start_completed_export_cell_wire(
  stream : CompletedOutputExport,
  column : Int32,
  cursor : CompletedExportRowProgress,
  writer : @encode.Writer,
  logical : Bool,
  until_step : Int32,
) -> CompletedExportIssue? {
  let cell = IndexedRows::read_cell(stream.rows, stream.row, column)
  if cell is Number(number) {
    // Keep the scalar wrapper and continuation slots at the original boundary.
    if !reserve_slots(cursor.workspace, 2) {
      return Some(Admission(CaptureLimit))
    }
    if enter_export_frame(stream, until_step) {
      return emit_export_number(writer, cursor, number, logical)
    } else {
      cursor.phase = EmitNumber(number, logical)
    }
  } else {
    match start_stepped_runtime_wire(cell, writer, cursor.workspace) {
      Ok(wire) => cursor.phase = EmitCell(wire, logical)
      Err(Workspace) => return Some(Admission(CaptureLimit))
      Err(Encoding(issue)) => return Some(Wire(Encoding(issue)))
    }
  }
  None
}

///|
fn completed_export_scalar_wire_bytes(value : Value) -> Int32? {
  match value {
    Null => Some(4)
    Boolean(value) => Some(if value { 4 } else { 5 })
    Number(_) => None
    Text(_) | Captured(_) => None
  }
}

///|
// Count every original transition, even when its continuation stays local.
// Stop before the next transition if a callback closed the source.
fn enter_export_frame(
  stream : CompletedOutputExport,
  until_step : Int32,
) -> Bool {
  if stream.poll_steps >= until_step || stream.source is None {
    return false
  }
  stream.poll_steps += 1
  true
}

///|
fn finish_scalar_measurement(
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
  bytes : Int32,
  is_null : Bool,
) -> CompletedExportIssue? {
  release_slots(cursor.workspace, 2)
  if bytes > stream.measurement_max_bytes {
    stream.measurement_refusal = Some({
      requested: bytes,
      available: stream.measurement_max_bytes,
      limit: stream.measurement_max_bytes,
    })
    return Some(Wire(Encoding(@encode.OutputLimit)))
  }
  return record_completed_export_cell_usage(
    stream, cursor, bytes, 1, 0, is_null,
  )
}

///|
// Keep the existing measurement poll and workspace admission without
// constructing a scalar wire writer.
fn start_completed_export_scalar_measurement(
  stream : CompletedOutputExport,
  until_step : Int32,
  cursor : CompletedExportRowProgress,
  bytes : Int32,
  is_null : Bool,
) -> CompletedExportIssue? {
  if !reserve_slots(cursor.workspace, 2) {
    return Some(Admission(CaptureLimit))
  }
  if enter_export_frame(stream, until_step) {
    return finish_scalar_measurement(stream, cursor, bytes, is_null)
  }
  cursor.phase = if is_null {
    null_scalar_measurement
  } else if short_scalar_measurements.get(bytes - 1) is Some(phase) {
    phase
  } else {
    MeasureScalar(bytes, false)
  }
  None
}

///|
// The measuring writer is released with the row cursor, before the save
// owner observes the failure. Keep only its original byte refusal.
fn cell_measurement_failure(
  stream : CompletedOutputExport,
  writer : @encode.Writer,
  issue : SteppedRuntimeWireIssue,
) -> CompletedExportIssue {
  match issue {
    Workspace => Admission(CaptureLimit)
    Encoding(cause) => {
      stream.measurement_refusal = @encode.observed_writer_byte_refusal(writer)
      Wire(Encoding(cause))
    }
  }
}

///|
fn start_completed_export_cell_measurement(
  until_step : Int32,
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
) -> CompletedExportIssue? {
  let cell = completed_export_progress_cell(stream, cursor)
  if completed_export_scalar_wire_bytes(cell) is Some(bytes) {
    return start_completed_export_scalar_measurement(
      stream,
      until_step,
      cursor,
      bytes,
      cell is Null,
    )
  }
  let writer = @encode.measuring_writer(
    stream.measurement_max_bytes,
    stream.measurement_max_nodes,
    stream.measurement_max_depth,
  ) catch {
    issue => return Some(Wire(Encoding(issue)))
  }
  let wire = match start_stepped_runtime_wire(cell, writer, cursor.workspace) {
    Ok(wire) => wire
    Err(issue) => {
      let failure = cell_measurement_failure(stream, writer, issue)
      @encode.cancel_writer(writer)
      return Some(failure)
    }
  }
  cursor.phase = MeasureWire(wire, writer)
  None
}

///|
fn start_completed_export_value_admission(
  until_step : Int32,
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
) -> CompletedExportIssue? {
  let column = stream.order.columns[cursor.column].1
  if !IndexedRows::cell_present(stream.rows, stream.row, column) {
    if !charge_node(stream.budget, 2) {
      return Some(Admission(CaptureLimit))
    }
    cursor.column += 1
    cursor.phase = MeasureColumn
    return None
  }
  let cell = IndexedRows::read_cell(stream.rows, stream.row, column)
  if cell is Number(number) {
    // Keep the workspace admission and defer the node charge to the same step.
    if !reserve_slots(cursor.workspace, 1) {
      return Some(Admission(CaptureLimit))
    }
    if enter_export_frame(stream, until_step) {
      return measure_export_number(until_step, stream, cursor, number)
    }
    cursor.phase = MeasureNumber(number)
  } else {
    guard start_stepped_measure_result(cell, cursor.workspace) is Some(measure) else {
      return Some(Admission(CaptureLimit))
    }
    cursor.phase = MeasureCell(measure)
  }
  None
}

///|
fn record_completed_export_cell_usage(
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  is_null : Bool,
) -> CompletedExportIssue? {
  let column = cursor.column
  // Reuse the measured value size for the row quote. Six bytes per UTF-16
  // key unit bounds escaping; quotes, a colon and a separator add four.
  cursor.full_wire_bound = Int64::min(
    2147483647L,
    cursor.full_wire_bound.to_int64() +
    bytes.to_int64() +
    4L +
    6L * stream.order.columns[column].0.length().to_int64(),
  ).to_int()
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
  if is_null {
    stream.column_null_rows[column] += 1
  }
  cursor.column += 1
  cursor.phase = MeasureColumn
  None
}

///|
fn measure_export_number(
  until_step : Int32,
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
  number : Double,
) -> CompletedExportIssue? {
  release_slots(cursor.workspace, 1)
  // The reserved slot has been released even if this step rejects.
  cursor.phase = MeasureColumn
  if !charge_node(stream.budget, 2) {
    return Some(Admission(CaptureLimit))
  }
  if @encode.canonical_small_integer_byte_count(number) is Some(bytes) {
    return start_completed_export_scalar_measurement(
      stream, until_step, cursor, bytes, false,
    )
  }
  return start_completed_export_cell_measurement(until_step, stream, cursor)
}

///|
fn measure_export_short_name(
  until_step : Int32,
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
) -> CompletedExportIssue? {
  release_slots(cursor.workspace, 1)
  cursor.phase = MeasureColumn
  let name = stream.order.columns[cursor.column].0
  if !charge_text(stream.budget, name) &&
    charge_stepped_measure_text(name, 0, stream.budget) is None {
    // A refusal keeps the debit for the same valid prefix.
    return Some(Admission(CaptureLimit))
  }
  return start_completed_export_value_admission(until_step, stream, cursor)
}

///|
fn advance_completed_export_row_frame(
  until_step : Int32,
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
  fund_references : ((Int64, Int64) -> Bool)?,
) -> CompletedExportIssue? {
  try {
    match cursor.phase {
      Begin => {
        if IndexedRows::row_width(stream.rows, stream.row) !=
          IndexedRows::column_count(stream.rows) {
          return Some(Wire(InvalidLayout))
        }
        if !charge_node(stream.budget, 1) {
          return Some(Admission(CaptureLimit))
        }
        if stream.references is Some(references) {
          if stream.row == 0 &&
            fund_references is Some(fund) &&
            fund_completed_export_references(stream, references, 0L, fund)
            is Some(issue) {
            return Some(issue)
          }
          if !reserve_slots(references.workspace, 1) {
            return Some(Admission(CaptureLimit))
          }
          references.rows.push([])
          cursor.phase = PrepareReferenceColumns
        } else {
          cursor.phase = MeasureColumn
        }
      }
      PrepareReferenceColumns => {
        let references = stream.references.unwrap()
        let row = references.rows[stream.row]
        if row.length() == IndexedRows::column_count(stream.rows) {
          cursor.phase = MeasureColumn
        } else {
          if !reserve_slots(references.workspace, 1) {
            return Some(Admission(CaptureLimit))
          }
          row.push([])
        }
      }
      MeasureColumn =>
        if cursor.column == stream.order.columns.length() {
          cursor.column = 0
          cursor.phase = BeginPayload
        } else {
          if !reserve_slots(cursor.workspace, 1) {
            return Some(Admission(CaptureLimit))
          }
          let name = stream.order.columns[cursor.column].0
          cursor.phase = if name.length() <= 64 {
            if enter_export_frame(stream, until_step) {
              return measure_export_short_name(until_step, stream, cursor)
            }
            MeasureShortName
          } else {
            MeasureName({
              frames: [SteppedTextNext(name, 0)],
              workspace: cursor.workspace,
              workspace_failed: false,
              reference_unavailable: false,
            })
          }
        }
      MeasureShortName =>
        return measure_export_short_name(until_step, stream, cursor)
      MeasureName(measure) | MeasureCell(measure) =>
        match advance_stepped_measure_result(measure, stream.budget) {
          SteppedMeasureContinue => ()
          SteppedMeasureLimit if measure.reference_unavailable =>
            return Some(Unavailable)
          SteppedMeasureLimit | SteppedMeasureWorkspaceLimit =>
            return Some(Admission(CaptureLimit))
          SteppedMeasureComplete => {
            clear_stepped_measure(measure)
            if cursor.phase is MeasureName(_) {
              return start_completed_export_value_admission(
                until_step, stream, cursor,
              )
            } else {
              return start_completed_export_cell_measurement(
                until_step, stream, cursor,
              )
            }
          }
        }
      MeasureNumber(number) =>
        return measure_export_number(until_step, stream, cursor, number)
      MeasureScalar(bytes, is_null) =>
        return finish_scalar_measurement(stream, cursor, bytes, is_null)
      MeasureWire(wire, writer) => {
        if stream.references is Some(references) &&
          wire.cursor is CapturedWire(captured) &&
          @admitted.wire_emit_next_reference(captured) is Some(reference) {
          if !@admitted.reference_available(reference) ||
            stream.source is None ||
            references.revoked ||
            !reserve_slots(references.workspace, 1) {
            return Some(Admission(InvalidCheckedRow))
          }
          if fund_references is Some(fund) {
            // These rows already have all their column slots. The remainder
            // of the live census is the references measured through this step.
            let occurrence_count = references.workspace.live.to_int64() -
              completed_export_reference_structure(
                stream.row + 1,
                IndexedRows::column_count(stream.rows),
              )
            if fund_completed_export_references(
                stream, references, occurrence_count, fund,
              )
              is Some(issue) {
              release_slots(references.workspace, 1)
              return Some(issue)
            }
          }
          let column = stream.order.columns[cursor.column].1
          references.rows[stream.row][column].push(Some(reference))
        }
        match advance_stepped_runtime_wire(wire) {
          Err(issue) =>
            return Some(cell_measurement_failure(stream, writer, issue))
          Ok(false) => ()
          Ok(true) => {
            let (bytes, nodes, depth) = @encode.finish_measurement_usage(writer)
            // The scalar cursor already holds the exact checked cell. The
            // admitted cursor consumes its frames, so keep the original
            // lookup for that branch.
            let is_null = match wire.cursor {
              ScalarWire(cell, _) => cell is Null
              CapturedWire(_) =>
                completed_export_progress_cell(stream, cursor)
                is Captured(@admitted.Null)
              TextWire(_) => false
            }
            return record_completed_export_cell_usage(
              stream, cursor, bytes, nodes, depth, is_null,
            )
          }
        }
      }
      BeginPayload | BeginLogical => {
        let logical = cursor.phase is BeginLogical
        @encode.begin_ordered_object(
          completed_export_progress_writer(stream, logical),
        )
        cursor.phase = if logical {
          EmitLogicalColumn
        } else {
          EmitPhysicalColumn
        }
      }
      EmitPhysicalColumn | EmitLogicalColumn => {
        let logical = cursor.phase is EmitLogicalColumn
        let writer = completed_export_progress_writer(stream, logical)
        if cursor.column == stream.order.columns.length() {
          @encode.end_object(writer)
          cursor.column = 0
          cursor.phase = if !logical &&
            stream.logical_writer is Some(_) &&
            stream.logical_mirror is None {
            BeginLogical
          } else {
            Complete
          }
        } else {
          let (name, column) = stream.order.columns[cursor.column]
          if !IndexedRows::cell_present(stream.rows, stream.row, column) {
            cursor.column += 1
          } else if name.length() > 64 {
            if !reserve_slots(cursor.workspace, 1) {
              return Some(Admission(CaptureLimit))
            }
            cursor.phase = EmitKey(
              @encode.start_ordered_key(writer, name),
              logical,
            )
          } else {
            if stream.ascii_keys[column] is Some(key) {
              @encode.ordered_prepared_ascii_key(writer, key)
            } else {
              @encode.ordered_key(writer, name)
            }
            return start_completed_export_cell_wire(
              stream, column, cursor, writer, logical, until_step,
            )
          }
        }
      }
      EmitKey(key, logical) =>
        if @encode.advance_ordered_key(key) {
          release_slots(cursor.workspace, 1)
          // Clear key custody before a fallible successor allocation.
          cursor.phase = if logical {
            EmitLogicalColumn
          } else {
            EmitPhysicalColumn
          }
          return start_completed_export_cell_wire(
            stream,
            stream.order.columns[cursor.column].1,
            cursor,
            completed_export_progress_writer(stream, logical),
            logical,
            until_step,
          )
        }
      EmitNumber(number, logical) =>
        return emit_export_number(
          completed_export_progress_writer(stream, logical),
          cursor,
          number,
          logical,
        )
      EmitCell(wire, logical) =>
        match advance_stepped_runtime_wire(wire) {
          Err(Workspace) => return Some(Admission(CaptureLimit))
          Err(Encoding(issue)) => return Some(Wire(Encoding(issue)))
          Ok(false) => ()
          Ok(true) => {
            cursor.column += 1
            cursor.phase = if logical {
              EmitLogicalColumn
            } else {
              EmitPhysicalColumn
            }
          }
        }
      Complete => ()
    }
    None
  } catch {
    issue => Some(Wire(Encoding(issue)))
  }
}

///|
// This runs at BeginPayload after the measuring cursor has returned. Keep
// both original writers in the peak. A drain may retain the byte builder,
// so include the earlier buffer bound beside the next row's writer frames.
// Source, order and reference backing belong to the export's constructor.
fn completed_export_row_writer_capacity(
  stream : CompletedOutputExport,
  bytes : Int32,
) -> ExecutionCapacity? {
  // The grow port reports total pending bytes, including an opening
  // delimiter already in the sink. The writer inventory includes the
  // current buffer itself; supply only the next row's increment here.
  let pending = @encode.observed_writer_usage(stream.writer).0 -
    stream.drained_bytes
  guard pending >= 0 && bytes >= pending else { return None }
  let fragment = bytes - pending
  // The original per-column maxima already include every measured row.
  // Their sum bounds earlier single-row buffers without revisiting values.
  // Allow one leading array delimiter and the same key/row framing used by
  // the measurement. The builder never receives more than its batch limit.
  let max_buffer = stream.max_batch_bytes.to_int64()
  let mut earlier = 4L
  for index, field in stream.order.columns {
    earlier += stream.column_max_value_bytes[index].to_int64() +
      4L +
      6L * field.0.length().to_int64()
    if earlier >= max_buffer {
      break
    }
  }
  let buffered_peak = Int64::min(earlier, max_buffer).to_int()
  // Each emitted JSON node needs at least one payload byte. The payload
  // writer admits the entire row before the logical writer visits it.
  let nodes = Int32::min(fragment, stream.measurement_max_nodes)
  let depth = Int32::min(nodes, stream.measurement_max_depth)
  guard @encode.buffered_hash_writer_next_construction_inventory(
      stream.writer,
      fragment,
      buffered_peak,
      nodes,
      depth,
    )
    is Some(payload) else {
    return None
  }
  let logical : @encode.HashWriterConstructionInventory = match
    stream.logical_writer {
    None =>
      {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }
    Some(writer) => {
      guard @encode.hash_writer_next_construction_inventory(
          writer, nodes, depth,
        )
        is Some(inventory) else {
        return None
      }
      inventory
    }
  }
  preparation_representation_cost({
    record_headers: payload.record_headers + logical.record_headers,
    reference_slots: payload.reference_slots + logical.reference_slots,
    scalar_words: payload.scalar_words + logical.scalar_words,
    owned_utf16_units: payload.owned_utf16_units + logical.owned_utf16_units,
    owned_wire_bytes: payload.owned_wire_bytes + logical.owned_wire_bytes,
  }).bind(bytes => execution_capacity(0L, bytes))
}

///|
// The original numerical slot limit bounds the row cursor before it starts.
// A cell measurement can own one auxiliary writer and one typed wire cursor
// while both export writers remain open. JsonData contributes at most one
// unordered key per open level; other runtime and canonical objects use the
// ordered writer. Values and physical Reference backing are borrowed.
fn completed_export_row_traversal_capacity(
  stream : CompletedOutputExport,
  slots : Int32,
) -> ExecutionCapacity? {
  let count = slots.to_int64()
  let depth = stream.measurement_max_depth
  guard @admitted.wire_emit_workspace_construction_inventory(slots)
    is Some(wire) &&
    @encode.hash_writer_live_key_inventory(depth, depth) is Some(measure) &&
    @shape.collection_construction_extent({
      // Row and Workspace, measurement and wire wrappers, and one bounded
      // frame vector plus its transition carriers.
      records: 10L + count,
      record_references: 18L + 2L * count,
      record_words: 21L + 3L * count,
      reference_arrays: 1L,
      reference_items: count,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(frames) else {
    return None
  }
  preparation_representation_cost({
    record_headers: frames.record_headers +
    wire.record_headers +
    measure.record_headers,
    reference_slots: frames.reference_slots +
    wire.reference_slots +
    measure.reference_slots,
    scalar_words: frames.scalar_words + wire.scalar_words + measure.scalar_words,
    owned_utf16_units: wire.owned_utf16_units + measure.owned_utf16_units,
    owned_wire_bytes: measure.owned_wire_bytes,
  }).bind(bytes => execution_capacity(0L, bytes))
}

///|
// The SAME row measurement already retained every cell's wire maximum. Only
// the physical payload writer needs draining; the logical hash stays continuous.
// Typed Text/key/reference cursors use their existing closed transition bound.
fn completed_export_payload_fragment_bound(
  stream : CompletedOutputExport,
  cursor : CompletedExportRowProgress,
) -> Int32 {
  match cursor.phase {
    EmitPhysicalColumn =>
      if cursor.column == stream.order.columns.length() {
        1 // closing object
      } else {
        let name = stream.order.columns[cursor.column].0
        // A short ordered key plus the possible opening Text quote. Long
        // keys retain their existing incremental cursor instead.
        6 * Int32::min(64, name.length()) + 5
      }
    EmitKey(_, false) => @admitted.wire_emit_fragment_byte_bound()
    EmitNumber(_, false) => stream.column_max_value_bytes[cursor.column]
    EmitCell(wire, false) =>
      match wire.cursor {
        CapturedWire(_) | TextWire(_) =>
          @admitted.wire_emit_fragment_byte_bound()
        ScalarWire(_, _) => stream.column_max_value_bytes[cursor.column]
      }
    _ => 0
  }
}

///|
/// A poll yields within a row, not only between rows. The ordinary row reader
/// returns complete rows. Physical batches may drain a provisional row across
/// frames; only the final receipt establishes identity. Caller-owned prepaid
/// backing and an optional numerical grow callback retain their own duties.
/// Traversal steps do not replace or double-charge logical value work.
pub fn advance_completed_output_export(
  stream : CompletedOutputExport,
  quantum : Int32,
  max_workspace_slots : Int32,
  batch~ : Bool = false,
  before_batch_growth~ : ((Int32) -> Result[Bool, CompletedExportIssue])? = None,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[CompletedOutputExportAdvance, CompletedExportIssue] {
  advance_completed_output_export_with_row_start(
    stream,
    quantum,
    max_workspace_slots,
    batch,
    before_batch_growth,
    None,
    fund_references~,
  )
}

///|
/// Commit an untouched export to the physical identity pass. Both payload
/// receipts still use the canonical writer and the same per-row byte ceiling.
pub fn start_completed_output_hash_only(
  stream : CompletedOutputExport,
) -> Result[Unit, CompletedExportIssue] {
  guard stream.batch_mode == 0 &&
    !stream.reading &&
    stream.source is Some(_) &&
    stream.logical_mirror is None else {
    return Err(Closed)
  }
  try {
    @encode.keep_buffered_hash_only(stream.writer)
    Ok(())
  } catch {
    issue => Err(Wire(Encoding(issue)))
  }
}

///|
/// Keep the original byte refusal after the export's normal cancellation.
pub fn completed_output_export_byte_refusal(
  stream : CompletedOutputExport,
) -> @encode.OutputByteRefusal? {
  if stream.measurement_refusal is Some(_) {
    return stream.measurement_refusal
  }
  match @encode.observed_writer_byte_refusal(stream.writer) {
    Some(refusal) => Some(refusal)
    None => stream.logical_writer.bind(@encode.observed_writer_byte_refusal)
  }
}

///|
/// Reuse the canonical payload for the logical hash while retaining both
/// writers and their distinct limits. Only an unread buffered export can link.
pub fn start_completed_output_logical_mirror(
  stream : CompletedOutputExport,
) -> Result[Unit, CompletedExportIssue] {
  guard stream.batch_mode == 0 &&
    !stream.reading &&
    stream.source is Some(_) &&
    stream.logical_writer is Some(writer) &&
    stream.logical_mirror is None else {
    return Err(Closed)
  }
  try {
    stream.logical_mirror = Some(
      @encode.start_array_hash_mirror(stream.writer, writer),
    )
    Ok(())
  } catch {
    issue => Err(Wire(Encoding(issue)))
  }
}

///|
pub fn take_completed_output_mirrored_payload(
  stream : CompletedOutputExport,
) -> Bytes? {
  stream.logical_mirror.bind(mirror => mirror.take_payload())
}

///|
fn drain_completed_export_output(
  stream : CompletedOutputExport,
) -> String raise @encode.EncodeFailure {
  match stream.logical_mirror {
    Some(mirror) => @encode.drain_array_hash_mirror(mirror)
    None => @encode.drain_hash_output(stream.writer)
  }
}

///|
/// Observe bytes already admitted by the original payload writer.
pub fn completed_output_export_emitted_bytes(
  stream : CompletedOutputExport,
) -> Int32 {
  @encode.observed_writer_usage(stream.writer).0
}

///|
/// Batch complete rows under the original per-row and transport wire ceiling.
/// The save owner may stop at a row observation boundary before draining.
/// An owner funding the reference inventory lends the same reservation from
/// the first poll. It receives new retained bytes and the current table's
/// growth workspace before any corresponding slot is held.
pub fn advance_completed_output_export_whole_rows(
  stream : CompletedOutputExport,
  quantum : Int32,
  max_workspace_slots : Int32,
  max_rows : Int32,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[(CompletedOutputExportAdvance, Int32), CompletedExportIssue] {
  let start_row = stream.row
  match
    advance_completed_output_export_with_row_start(
      stream,
      quantum,
      max_workspace_slots,
      true,
      None,
      None,
      whole_rows=Some(max_rows),
      fund_references~,
    ) {
    Ok(progress) => Ok((progress, stream.row - start_row))
    Err(issue) => Err(issue)
  }
}

///|
fn advance_completed_output_export_with_row_start(
  stream : CompletedOutputExport,
  quantum : Int32,
  max_workspace_slots : Int32,
  batch : Bool,
  before_batch_growth : ((Int32) -> Result[Bool, CompletedExportIssue])?,
  before_row_start : (() -> Result[Bool, CompletedExportIssue])?,
  whole_rows~ : Int32? = None,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[CompletedOutputExportAdvance, CompletedExportIssue] {
  if stream.reading {
    return Err(Closed)
  }
  stream.poll_steps = 0
  if quantum <= 0 {
    return Err(Closed)
  }
  let row_count = IndexedRows::row_count(stream.rows)
  let row_limit = whole_rows.unwrap_or(2147483647)
  if max_workspace_slots < 0 || row_limit < 1 {
    return Err(Admission(InvalidCaptureLimits))
  }
  let stop_row = stream.row + Int32::min(row_count - stream.row, row_limit)
  stream.reading = true
  let result = (fn() -> Result[
    CompletedOutputExportAdvance,
    CompletedExportIssue,
  ] {
    guard stream.source is Some(source) else { return Err(Closed) }
    if !completed_output_available(source) {
      return Err(Unavailable)
    }
    if stream.source is None {
      return Err(Closed)
    }
    let mode = if !batch { 1 } else if whole_rows is Some(_) { 3 } else { 2 }
    if stream.batch_mode != 0 && stream.batch_mode != mode {
      return Err(Closed)
    }
    stream.batch_mode = mode
    if stream.row == row_count {
      return Ok({ batch: None, complete: true, steps: 0, })
    }
    while stream.poll_steps < quantum {
      let step = stream.poll_steps
      if stream.source is None {
        return Err(Closed)
      }
      if stream.pending_row is None {
        // A batch must retain the original per-row availability fence even
        // when the next row starts within this same finite poll.
        if step > 0 && !completed_output_available(source) {
          return Err(Unavailable)
        }
        if stream.source is None {
          return Err(Closed)
        }
        if before_row_start is Some(reserve) {
          let funded = match reserve() {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if stream.source is None ||
            !completed_output_available(source) ||
            stream.source.map(original => physical_equal(original, source)) !=
            Some(true) {
            return Err(Unavailable)
          }
          if !funded {
            return Err(Admission(CaptureLimit))
          }
        }
        let cursor = match stream.spare_row {
          Some(cursor) if cursor.workspace.limit == max_workspace_slots => {
            cursor.workspace.peak = 0
            cursor.column = 0
            cursor.full_wire_bound = 3
            cursor.phase = Begin
            cursor.closed = false
            cursor
          }
          _ =>
            {
              workspace: row_workspace(max_workspace_slots),
              column: 0,
              full_wire_bound: 3,
              phase: Begin,
              closed: false,
            }
        }
        stream.spare_row = None
        if !reserve_slots(cursor.workspace, 1) {
          return Err(Admission(CaptureLimit))
        }
        stream.pending_row = Some(cursor)
      }
      let cursor = stream.pending_row.unwrap()
      if max_workspace_slots != cursor.workspace.limit {
        return Err(Admission(InvalidCaptureLimits))
      }
      if batch && cursor.phase is BeginPayload && stream.row > 0 {
        let pending = @encode.observed_writer_usage(stream.writer).0 -
          stream.drained_bytes
        if pending > 0 &&
          cursor.full_wire_bound > stream.max_batch_bytes - pending {
          let part = drain_completed_export_output(stream) catch {
            issue => return Err(Wire(Encoding(issue)))
          }
          stream.drained_bytes = @encode.observed_writer_usage(stream.writer).0
          return Ok({ batch: Some(part), complete: false, steps: step, })
        }
      }
      if cursor.phase is BeginPayload && before_batch_growth is Some(reserve) {
        let pending = @encode.observed_writer_usage(stream.writer).0 -
          stream.drained_bytes
        // Cell bytes were measured by this same traversal. The existing key
        // escape bound covers this row, never the configured future frame.
        let next = Int64::min(
          2147483647L,
          pending.to_int64() + cursor.full_wire_bound.to_int64(),
        ).to_int()
        let funded = match reserve(next) {
          Err(issue) => return Err(issue)
          Ok(value) => value
        }
        if stream.source is None ||
          !completed_output_available(source) ||
          stream.source is None {
          return Err(Unavailable)
        }
        if !funded {
          // Only a definite pre-acquisition policy refusal can defer by
          // flushing earlier complete rows. Unknown growth returns Err.
          if pending > 0 && stream.row > 0 {
            let part = drain_completed_export_output(stream) catch {
              issue => return Err(Wire(Encoding(issue)))
            }
            stream.drained_bytes = @encode.observed_writer_usage(stream.writer).0
            return Ok({ batch: Some(part), complete: false, steps: step, })
          }
          return Err(Admission(CaptureLimit))
        }
      }
      // The mirrored Save appends provisional physical bytes. Its row
      // allowance still advances only after the original row is complete.
      let fragment_row = batch &&
        (whole_rows is None || stream.logical_mirror is Some(_)) &&
        cursor.full_wire_bound > stream.max_batch_bytes
      if fragment_row {
        let pending = @encode.observed_writer_usage(stream.writer).0 -
          stream.drained_bytes
        // Physical fragments keep the SAME bounded writer whether its caller
        // prepaid export backing or supplied the original growth callback.
        // The callback, when present, has already funded this measured row.
        // Drain before the next bounded emission without changing either
        // funding path or entering Resource admission for every fragment.
        if pending > 0 &&
          completed_export_payload_fragment_bound(stream, cursor) >
          stream.max_batch_bytes - pending {
          let part = drain_completed_export_output(stream) catch {
            issue => return Err(Wire(Encoding(issue)))
          }
          stream.drained_bytes = @encode.observed_writer_usage(stream.writer).0
          return Ok({ batch: Some(part), complete: false, steps: step, })
        }
      }
      // Record entry before a frame can fail and clear its private cursor.
      // This is traversal progress, not another logical value-admission charge.
      stream.poll_steps += 1
      // Fragment callers must still get the drain check before every frame.
      let until_step = if batch && (whole_rows is None || fragment_row) {
        stream.poll_steps
      } else {
        quantum
      }
      if advance_completed_export_row_frame(
          until_step, stream, cursor, fund_references,
        )
        is Some(issue) {
        return Err(issue)
      }
      if stream.source is None {
        return Err(Closed)
      }
      if cursor.phase is Complete {
        if stream.logical_mirror is Some(mirror) {
          @encode.check_array_hash_mirror(mirror) catch {
            issue => return Err(Wire(Encoding(issue)))
          }
        }
        close_completed_export_row(cursor)
        stream.pending_row = None
        stream.row += 1
        if batch && stream.row < row_count {
          // Only completed scratch is retained. Later rows still reserve the
          // original slots and measure using their own current value.
          stream.spare_row = Some(cursor)
        }
        let bytes = @encode.observed_writer_usage(stream.writer).0
        if !batch ||
          stream.row == row_count ||
          bytes - stream.drained_bytes == stream.max_batch_bytes {
          let part = drain_completed_export_output(stream) catch {
            issue => return Err(Wire(Encoding(issue)))
          }
          stream.drained_bytes = bytes
          return Ok({
            batch: Some(part),
            complete: false,
            steps: stream.poll_steps,
          })
        }
        if stream.row == stop_row {
          return Ok({ batch: None, complete: false, steps: stream.poll_steps, })
        }
      }
    }
    Ok({ batch: None, complete: false, steps: quantum, })
  })()
  stream.reading = false
  if result is Err(_) {
    cancel_completed_output_export(stream)
  }
  result
}

///|
/// Actual transitions entered by the last poll, including a failing frame.
/// Cancellation retains this observation; the next poll resets it.
pub fn completed_output_export_poll_steps(
  stream : CompletedOutputExport,
) -> Int32 {
  stream.poll_steps
}

///|
/// Constant-time completion observation; it enters no new row frame. This is
/// not a canonical receipt or permission to release the borrowed producer.
pub fn completed_output_export_rows_complete(
  stream : CompletedOutputExport,
) -> Result[Bool, CompletedExportIssue] {
  guard stream.source is Some(source) else { return Err(Closed) }
  if !completed_output_available(source) {
    return Err(Unavailable)
  }
  Ok(stream.row == IndexedRows::row_count(stream.rows))
}
