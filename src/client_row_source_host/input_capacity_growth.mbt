///|
// Construction DATA/cursors on the existing RowRun, not another Resource,
// input, admission verdict or cleanup owner. Actual pages grow this same
// reservation; advertised future retention/wire ceilings do not allocate it.
priv struct RowInputProgress {
  mut nodes : Int64
  mut text : Int64
  mut rows : Int64
  mut tokens : Int64
  mut working_frames : Int32
  mut preflight : @source.JsonSourcePreflight?
  mut parser : @source.JsonParse?
  mut listing_report : RowListingReports?
  mut materialized_rows : (Int64, Int32)?
  mut projected_backing_bytes : Int64
  mut projected_peak : Int64
}

///|
fn cancel_row_input_progress(run : RowRun) -> Unit {
  if run.input_progress is Some(progress) {
    if progress.preflight is Some(cursor) {
      @source.cancel_json_source_preflight(cursor)
      progress.preflight = None
    }
    if progress.parser is Some(cursor) {
      @source.cancel_json_parse(cursor)
      progress.parser = None
    }
  }
}

///|
fn row_input_read_current(run : RowRun, read : RowSourceRead) -> Bool {
  !run.closed &&
  read.open &&
  run.attempt.state is Reading(original) &&
  physical_equal(original, read)
}

///|
// Counts are upper bounds on ACTUALLY received/borrowed page occurrences.
// Typed values stay with the same provider original until physical cleanup;
// only their checked row/presence arrays are constructed by this receiver.
fn fund_row_input_page(
  run : RowRun,
  read : RowSourceRead,
  nodes : Int64,
  text : Int64,
  rows : Int64,
  body_bytes : Int32,
  geometry : @source.JsonSourceGeometry?,
  transient~ : Bool = false,
) -> Result[Unit, RowHostIssue] {
  guard run.configuration is InputConfiguration(acquisition) &&
    run.input_progress is Some(progress) &&
    row_input_read_current(run, read) else {
    return Err(InvalidState)
  }
  guard @execution.checked_preparation_add_product(progress.nodes, nodes, 1L)
    is Some(next_nodes) &&
    @execution.checked_preparation_add_product(progress.text, text, 1L)
    is Some(next_text) &&
    @execution.checked_preparation_add_product(progress.rows, rows, 1L)
    is Some(next_rows) &&
    row_input_phase_capacity(
      acquisition.preparation,
      next_nodes,
      next_text,
      next_rows,
      progress.tokens,
      body_bytes,
      geometry,
    )
    is Some(capacity) else {
    return Err(Physical(InvalidLimits))
  }
  let materialized = progress.materialized_rows
    .map(rows => rows.0)
    .unwrap_or(0L)
  let capacity = match
    add_row_input_materialized_capacity(
      capacity,
      materialized,
      progress.projected_backing_bytes,
    ).bind(base => row_input_working_capacity(base, progress.working_frames)) {
    Some(value) => value
    None => return Err(Physical(InvalidLimits))
  }
  match grow_row_input_capacity(run, acquisition, capacity) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !row_input_read_current(run, read) {
    return Err(InvalidState)
  }
  if !transient {
    progress.nodes = next_nodes
    progress.text = next_text
    progress.rows = next_rows
  }
  Ok(())
}

///|
// Physical bytes are charged by the original page ticket before this entry.
// Fund UTF8 decoding/preflight, then the actual Source geometry before tree,
// indexed decode and typed admission. Transfer the SAME preserving parser.
fn prepare_row_input_page(
  run : RowRun,
  read : RowSourceRead,
  body : Bytes,
  transient : Bool,
) -> Result[@source.Node, RowHostIssue] {
  if body.length() > read.page_limits.max_bytes || read.listing is Some(_) {
    return Err(Source(InvalidPage))
  }
  match
    fund_row_input_page(run, read, 0L, 0L, 0L, body.length(), None, transient~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let text = @utf8.decode(body) catch { _ => return Err(Source(InvalidPage)) }
  let cursor = match
    @source.start_json_source_preflight(
      text,
      {
        max_input_bytes: read.page_limits.max_bytes,
        max_nodes: read.page_limits.max_nodes,
        max_depth: read.page_limits.max_depth,
      },
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(Source(InvalidPage))
  }
  let progress = run.input_progress.unwrap()
  progress.preflight = Some(cursor)
  let actual = while true {
    match @source.advance_json_source_preflight(cursor, 1024) {
      Ok(JsonSourceContinue(_)) => ()
      Ok(JsonSourceReady(actual, ..)) => break actual
      _ => return Err(Source(InvalidPage))
    }
  } nobreak {
    return Err(Source(InvalidPage))
  }
  match
    fund_row_input_page(
      run,
      read,
      actual.node_upper.to_int64(),
      actual.input_bytes.to_int64(),
      actual.objects.to_int64(),
      body.length(),
      Some(actual),
      transient~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let parser = match @source.take_json_source_parser(cursor) {
    Ok(value) => value
    Err(_) => return Err(Source(InvalidPage))
  }
  progress.preflight = None
  progress.parser = Some(parser)
  while true {
    match @source.advance_json_parse(parser, 1024) {
      Ok(JsonParseContinue(_)) => ()
      Ok(JsonParseComplete(parsed, ..)) => {
        progress.parser = None
        return Ok(parsed.node)
      }
      _ => return Err(Source(InvalidPage))
    }
  } nobreak {
    Err(Source(InvalidPage))
  }
}

///|
// Dense JSON pages admitted entirely here keep only the input buffer's
// measured values. Projected trees, listing reports and mixed-order borrowed
// values keep their original accounting.
fn row_input_json_page_transient(run : RowRun, read : RowSourceRead) -> Bool {
  read.keyed is None &&
  read.reference_issuer is None &&
  read.measured_json_rows == read.rows &&
  @schema.all_fields_required(read.schema) &&
  run.input_progress is Some(progress) &&
  progress.nodes == 0L &&
  progress.listing_report is None
}

///|
// The parser, index and checked-cell temporaries have returned. Retain the
// admitted rows, provider backing and original reader scratch on the very
// same reservation before another page can enter.
fn return_row_input_page_workspace(
  run : RowRun,
  read : RowSourceRead,
  body_bytes : Int32,
) -> Result[Unit, RowHostIssue] {
  guard run.configuration is InputConfiguration(acquisition) &&
    run.physical is Some(physical) &&
    run.input_progress is Some(progress) &&
    @execution.admitted_input_retained_geometry(read.input) is Some(measured) &&
    @execution.checked_preparation_add_product(
      progress.projected_backing_bytes,
      body_bytes.to_int64(),
      2L,
    )
    is Some(backing) else {
    return Err(Physical(InvalidLimits))
  }
  // Retained strings may be slices of this page's decoded UTF-16 backing.
  progress.projected_backing_bytes = backing
  guard row_input_progress_capacity(
      acquisition.preparation,
      progress,
      measured.0,
    ).bind(base => row_input_working_capacity(base, progress.working_frames))
    is Some(capacity) else {
    return Err(Physical(InvalidLimits))
  }
  let (retained, execution) = match
    row_input_reservation_amounts(run, physical, acquisition, capacity, 0L, 0L) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @resources.reduce_execution_reservation_capacity(
      physical.ledger,
      physical.reservation,
      retained,
      execution,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  // The ledger's original current observer may have stopped this read.
  if !row_input_read_current(run, read) {
    return Err(InvalidState)
  }
  progress.materialized_rows = Some(measured)
  Ok(())
}

///|
// Existing validators use one key's tuple/map at a time, then retire it before
// moving to another key. The hashing writer emits incrementally: no full
// future max_bytes wire is constructed. Cover actual rows/schema/value nodes
// plus its shared writer inventory before constructing either original cursor.
fn fund_row_input_capture(
  run : RowRun,
  acquisition : RowInputAcquisition,
  rows : @execution.CapturedRows,
) -> Result[Unit, RowHostIssue] {
  guard run.input_progress is Some(progress) else { return Err(InvalidState) }
  let usage = @execution.captured_usage(rows)
  let count = @execution.captured_row_count(rows).to_int64()
  let width = @schema.field_count(acquisition.preparation.schema).to_int64()
  let measured_only = progress.materialized_rows is Some(_) &&
    progress.rows == 0L &&
    progress.nodes == 0L
  let key_width = if measured_only {
    @execution.captured_input_validation_key_width(rows).to_int64()
  } else {
    width
  }
  let key_rows = if key_width == 0L { 0L } else { count }
  if progress.materialized_rows is None {
    progress.nodes = Int64::max(progress.nodes, usage.nodes.to_int64())
    progress.text = Int64::max(progress.text, usage.text_bytes.to_int64())
    progress.rows = Int64::max(progress.rows, count)
  }
  let retained = progress.materialized_rows.map(rows => rows.0).unwrap_or(0L)
  let observed_capacity = row_input_progress_capacity(
    acquisition.preparation,
    progress,
    retained,
  )
  guard observed_capacity is Some(base) &&
    @shape.collection_construction_extent({
      // Same validation control, key cursor, current tuple and Map entries;
      // score iterator, supplied-read and row-identity column permutations.
      records: 32L + key_rows * (key_width + 1L),
      record_references: 64L + key_rows * key_width,
      record_words: 64L + key_rows * key_width,
      reference_arrays: key_rows + 6L,
      reference_items: key_rows * key_width + 4L * width,
      scalar_arrays: 3L,
      scalar_items: width * 3L,
      maps: 1L,
      map_entries: key_rows,
    })
    is Some(validation) &&
    @execution.preparation_representation_cost({
      record_headers: validation.record_headers,
      reference_slots: validation.reference_slots,
      scalar_words: validation.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(validation_bytes) else {
    return Err(Physical(InvalidLimits))
  }
  let keys = match progress.materialized_rows {
    Some((_, largest_row)) if measured_only =>
      // The identity writer serializes one row at a time. Tagged values
      // contribute at most two live key slots per admitted syntax node.
      largest_row.to_int64() * 2L + width * 4L + 32L
    _ => usage.nodes.to_int64() + width + 16L
  }
  if keys > 2147483647L {
    return Err(Physical(InvalidLimits))
  }
  guard @encode.hash_writer_live_key_inventory(
      keys.to_int(),
      Int32::min(acquisition.preparation.limits.wire.max_depth, keys.to_int()),
    )
    is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
      owned_wire_bytes: writer.owned_wire_bytes,
    })
    is Some(writer_bytes) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(base),
      validation_bytes,
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(execution, writer_bytes, 1L)
    is Some(execution) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(base),
      execution,
    )
    is Some(capacity) else {
    return Err(Physical(InvalidLimits))
  }
  let capacity = match
    row_input_working_capacity(capacity, progress.working_frames) {
    Some(value) => value
    None => return Err(Physical(InvalidLimits))
  }
  grow_row_input_capacity(run, acquisition, capacity)
}

///|
fn row_input_capture_retained(run : RowRun) -> Int64? {
  guard run.configuration is InputConfiguration(acquisition) &&
    run.input_progress is Some(progress) else {
    return None
  }
  let retained = progress.materialized_rows.map(rows => rows.0).unwrap_or(0L)
  let capacity = row_input_progress_capacity(
    acquisition.preparation,
    progress,
    retained,
    retain_wire=acquisition.preparation.file_listing is Some(_) ||
      acquisition.preparation.listing_rows is Some(_),
  )
  capacity.map(@execution.execution_capacity_retained_bytes)
}

///|
fn new_row_input_progress() -> RowInputProgress {
  {
    nodes: 0L,
    text: 0L,
    rows: 0L,
    tokens: 0L,
    working_frames: 0,
    materialized_rows: None,
    projected_backing_bytes: 0L,
    projected_peak: 0L,
    preflight: None,
    parser: None,
    listing_report: None,
  }
}

///|
fn row_input_progress_capacity(
  preparation : RowInputPreparation,
  progress : RowInputProgress,
  retained : Int64,
  retain_wire~ : Bool = true,
) -> @execution.ExecutionCapacity? {
  row_input_phase_capacity(
    preparation,
    progress.nodes,
    progress.text,
    progress.rows,
    progress.tokens,
    0,
    None,
    retain_wire~,
  ).bind(base => {
    add_row_input_materialized_capacity(
      base,
      retained,
      progress.projected_backing_bytes,
    )
  })
}

///|
fn add_row_input_materialized_capacity(
  base : @execution.ExecutionCapacity,
  observed_retained : Int64,
  backing_bytes : Int64,
) -> @execution.ExecutionCapacity? {
  guard @execution.checked_preparation_add_product(
      observed_retained, backing_bytes, 1L,
    )
    is Some(observed_retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(base),
      observed_retained,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(base),
      observed_retained,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
priv enum RowInputValueFrame {
  Value(@admitted.Value)
  ArrayNext(@admitted.FrozenArray[@admitted.Value], Int32)
  ObjectNext(@admitted.FrozenArray[(String, @admitted.Value)], Int32)
}

///|
// One page-local geometry walk over immutable provider DATA. It reuses one
// pending buffer across cells. Local counters do not cross Resource/current
// boundaries; only an exhausted frame window asks for a larger buffer chunk.
fn count_row_input_values(
  rows : Array[Array[@admitted.CheckedValue]],
  initial_frames : Int32,
  grow_frames : (Int32) -> Result[Unit, RowHostIssue],
) -> Result[(Int64, Int32, Int32), RowHostIssue] {
  if initial_frames < 1 {
    return Err(InvalidState)
  }
  let mut window = initial_frames
  let mut largest = 0
  let mut retained = 0L
  let pending : Array[RowInputValueFrame] = []
  for row in rows {
    let mut nodes = 1L
    guard @execution.checked_preparation_add_product(
        retained,
        @execution.estimated_row_storage_bytes(row.length()),
        1L,
      )
      is Some(next) else {
      return Err(Physical(InvalidLimits))
    }
    retained = next
    for checked in row {
      pending.push(Value(checked.value))
      while pending.pop() is Some(frame) {
        let pushes = match frame {
          Value(@admitted.Array(values)) =>
            if @admitted.element_count(values) == 0 {
              0
            } else {
              1
            }
          Value(@admitted.Object(values)) =>
            if @admitted.element_count(values) == 0 {
              0
            } else {
              1
            }
          Value(@admitted.JsonData(_)) => 1
          Value(_) => 0
          ArrayNext(values, index) =>
            if index + 1 < @admitted.element_count(values) {
              2
            } else {
              1
            }
          ObjectNext(values, index) =>
            if index + 1 < @admitted.element_count(values) {
              2
            } else {
              1
            }
        }
        if pending.length() > window - pushes {
          if window > 1073741823 {
            return Err(Physical(InvalidLimits))
          }
          let next = window * 2
          match grow_frames(next) {
            Ok(_) => window = next
            Err(issue) => return Err(issue)
          }
        }
        let (count, bytes) = match frame {
          Value(value) => {
            let count = match value {
              @admitted.Array(values) if @admitted.element_count(values) > 0 => {
                pending.push(ArrayNext(values, 0))
                1L
              }
              @admitted.Object(values) if @admitted.element_count(values) > 0 => {
                pending.push(ObjectNext(values, 0))
                1L
              }
              @admitted.JsonData(payload) => {
                pending.push(Value(payload))
                1L
              }
              @admitted.Vector(values) =>
                1L + @admitted.element_count(values).to_int64()
              _ => 1L
            }
            (count, @execution.estimated_admitted_value_storage_bytes(value))
          }
          ArrayNext(values, index) => {
            if index + 1 < @admitted.element_count(values) {
              pending.push(ArrayNext(values, index + 1))
            }
            pending.push(Value(@admitted.element_at(values, index).unwrap()))
            (0L, 0L)
          }
          ObjectNext(values, index) => {
            let (name, value) = @admitted.element_at(values, index).unwrap()
            if index + 1 < @admitted.element_count(values) {
              pending.push(ObjectNext(values, index + 1))
            }
            pending.push(Value(value))
            (1L, @execution.estimated_text_storage_bytes(name.length()))
          }
        }
        guard @execution.checked_preparation_add_product(nodes, count, 1L)
          is Some(next_nodes) &&
          @execution.checked_preparation_add_product(retained, bytes, 1L)
          is Some(next_retained) else {
          return Err(Physical(InvalidLimits))
        }
        nodes = next_nodes
        retained = next_retained
      }
    }
    if nodes > 2147483647L {
      return Err(Physical(InvalidLimits))
    }
    largest = Int32::max(largest, nodes.to_int())
  }
  Ok((retained, largest, window))
}

///|
// Same shared constructor owner for the metadata walk and existing input
// measurement stack. Doubling is actual buffer growth, not a future data cap.
fn row_input_working_capacity(
  base : @execution.ExecutionCapacity,
  frames : Int32,
) -> @execution.ExecutionCapacity? {
  if frames == 0 {
    return Some(base)
  }
  let slots = frames.to_int64()
  guard @shape.collection_construction_extent({
      records: slots * 2L + 8L,
      record_references: slots * 2L + 8L,
      record_words: slots * 4L + 8L,
      reference_arrays: 2L,
      reference_items: slots * 2L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(buffer) &&
    @execution.preparation_representation_cost({
      record_headers: buffer.record_headers,
      reference_slots: buffer.reference_slots,
      scalar_words: buffer.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(base),
      bytes,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(
    @execution.execution_capacity_retained_bytes(base),
    execution,
  )
}

///|
fn fund_row_input_value_window(
  run : RowRun,
  read : RowSourceRead,
  frames : Int32,
) -> Result[Unit, RowHostIssue] {
  guard run.configuration is InputConfiguration(acquisition) &&
    run.input_progress is Some(progress) &&
    row_input_read_current(run, read) else {
    return Err(InvalidState)
  }
  if frames <= progress.working_frames {
    return Ok(())
  }
  let retained = progress.materialized_rows.map(rows => rows.0).unwrap_or(0L)
  guard row_input_progress_capacity(acquisition.preparation, progress, retained)
    is Some(base) &&
    row_input_working_capacity(base, frames) is Some(capacity) else {
    return Err(Physical(InvalidLimits))
  }
  match grow_row_input_capacity(run, acquisition, capacity) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !row_input_read_current(run, read) {
    return Err(InvalidState)
  }
  progress.working_frames = frames
  Ok(())
}

///|
fn fund_row_input_values(
  run : RowRun,
  read : RowSourceRead,
  rows : Array[Array[@admitted.CheckedValue]],
  received_bytes : Int64,
) -> Result[Unit, RowHostIssue] {
  if rows.is_empty() {
    return Ok(())
  }
  match fund_row_input_value_window(run, read, 16) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let progress = run.input_progress.unwrap()
  let (bytes, nodes, _) = match
    count_row_input_values(rows, progress.working_frames, frames => {
      fund_row_input_value_window(run, read, frames)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.configuration is InputConfiguration(acquisition) &&
    row_input_read_current(run, read) else {
    return Err(InvalidState)
  }
  let (previous, largest) = progress.materialized_rows.unwrap_or((0L, 0))
  // Typed values can borrow decoded text from the accepted response.
  guard @execution.checked_preparation_add_product(previous, bytes, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(retained, received_bytes, 2L)
    is Some(retained) &&
    row_input_progress_capacity(acquisition.preparation, progress, retained)
    is Some(base) &&
    row_input_working_capacity(base, progress.working_frames) is Some(capacity) else {
    return Err(Physical(InvalidLimits))
  }
  match grow_row_input_capacity(run, acquisition, capacity) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !row_input_read_current(run, read) {
    return Err(InvalidState)
  }
  progress.materialized_rows = Some((retained, Int32::max(largest, nodes)))
  Ok(())
}
