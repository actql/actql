///|
fn result_read_wire_controls() -> Int64? {
  let source = @source.json_source_preflight_control_extent()
  let work = @resources.preparation_phase_work_continuation64_construction_inventory()
  // Two retained Some carriers2H2R2W; the operation's result/tuple and
  // borrowed owner/input/wire roots2H6R6W. Source owns its parser/poll/geometry
  // inventory; Work owns its same original state and continuation closures.
  @execution.preparation_representation_cost({
    record_headers: 4L + source.record_headers + work.record_headers,
    reference_slots: 8L + source.reference_slots + work.reference_slots,
    scalar_words: 8L + source.scalar_words + work.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
/// One finite scan envelope on the SAME original READ, before physical rows.
/// Actual UTF16 preflight work plus each row's final transition fits the
/// selected payload bytes + row count. Returning never refills that work.
pub fn[I] begin_request_result_read_wire(
  owner : ClientRequestPreparation[I],
  input : I,
  payload_bytes : Int64,
  row_count : Int64,
  preserve_window~ : Bool = false,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.phase == ResultRead &&
    owner.result_read is Some(read) &&
    read.wire_work is None &&
    !result_read_metadata_active(owner) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if payload_bytes < 0L || row_count < 0 {
    return Err(Policy)
  }
  guard @execution.checked_preparation_add_product(payload_bytes, row_count, 1L)
    is Some(maximum) else {
    return Err(Policy)
  }
  let controls = result_read_wire_controls().unwrap()
  let old = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  owner.phase = Selecting
  let reserved = @resources.reserve_working_preparation_phase(
    owner.capacity,
    input,
    old.0 + controls,
    old.1 + controls,
  )
  owner.phase = ResultRead
  match reserved {
    Err(issue) => return Err(Capacity(issue))
    Ok(_) => ()
  }
  read.base_retention += controls
  read.base_execution += controls
  let work = match
    @resources.begin_preparation_phase_work_continuation64(
      owner.capacity,
      input,
      @resources.ShapeInspection,
      maximum,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  read.wire_work = Some(work)
  read.preserve_window = preserve_window
  @resources.return_preparation_phase_work_continuation64(work).map_err(issue => {
    Work(issue)
  })
}

///|
/// Before physical framer growth, retain ALL original buffers/Text/wire terms.
/// Only the not-yet-constructed JSON forests wait for actual raw geometry.
pub fn[I] grow_request_result_read_frame(
  owner : ClientRequestPreparation[I],
  input : I,
  units : Int32,
) -> Result[(Int32, Int32), ClientRequestPreparationIssue] {
  guard owner.phase == ResultRead &&
    owner.result_read is Some(read) &&
    read.wire_work is Some(_) &&
    !result_read_metadata_active(owner) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if units < 0 || units > read.max_row {
    return Err(Policy)
  }
  if units <= read.row_units {
    return Ok((read.row_units, read.window))
  }
  let high = Int32::min(
    read.max_row,
    Int32::max(
      units,
      if read.row_units > read.max_row / 2 {
        read.max_row
      } else {
        Int32::max(32, read.row_units * 2)
      },
    ),
  )
  reserve_request_result_read_row_cost(
    owner,
    input,
    read,
    high,
    result_read_row_nodes_cost(high, 0).unwrap(),
    shrink_window=!read.preserve_window,
  )
}

///|
fn start_result_read_wire_preflight(
  read : ClientRequestResultReadBudget,
  wire : String,
) -> Result[@source.JsonSourcePreflight, @source.ParseError] {
  // The serializer retains its own grammar and depth policy.
  @source.start_json_source_preflight(
    wire,
    {
      max_input_bytes: read.max_row,
      max_nodes: read.max_nodes,
      max_depth: read.max_nodes,
    },
    data_keys=true,
  )
}

///|
fn advance_result_read_wire_preflight(
  cursor : @source.JsonSourcePreflight,
  work : @resources.PreparationPhaseWorkContinuation64,
  quantum : Int32,
) -> Result[Int32?, ClientRequestPreparationIssue] {
  let (spent, result) = match
    @source.advance_json_source_preflight(cursor, quantum) {
    Ok(@source.JsonSourceContinue(work~)) => (work, Ok(None))
    Ok(@source.JsonSourceReady(geometry, work~)) =>
      (work, Ok(Some(geometry.node_upper)))
    Ok(@source.JsonSourceFailed(_, work~)) =>
      (work, Err(ClientRequestPreparationIssue::Policy))
    Err(_) => return Err(Policy)
  }
  @resources.spend_preparation_phase_work_continuation64(work, spent.to_int64())
  .map_err(issue => ClientRequestPreparationIssue::Work(issue))
  .bind(_ => result)
}

///|
/// Fund the maximum serial codec demand of one already framed input batch.
/// The reader owns the current boundary. Scanning never leaves this scope.
pub fn[I] fund_request_result_read_wire_rows(
  owner : ClientRequestPreparation[I],
  input : I,
  rows : FixedArray[String],
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.phase == ResultRead &&
    owner.result_read is Some(read) &&
    read.wire_work is Some(work) &&
    !result_read_metadata_active(owner) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if rows.is_empty() {
    return Ok(())
  }
  match @resources.resume_preparation_phase_work_continuation64(work) {
    Err(issue) => return Err(Work(issue))
    Ok(_) => ()
  }
  owner.phase = Selecting
  let scanned = inspect_result_read_wire_rows(read, work, rows)
  let returned = @resources.return_preparation_phase_work_continuation64(work)
  owner.phase = ResultRead
  let nodes = match scanned {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  if returned is Err(issue) {
    return Err(Work(issue))
  }
  let row = result_read_row_nodes_cost(read.row_units, nodes).unwrap()
  reserve_request_result_read_row_cost(
    owner,
    input,
    read,
    read.row_units,
    row,
    shrink_window=false,
  ).map(_ => ())
}

///|
fn inspect_result_read_wire_rows(
  read : ClientRequestResultReadBudget,
  work : @resources.PreparationPhaseWorkContinuation64,
  rows : FixedArray[String],
) -> Result[Int32, ClientRequestPreparationIssue] {
  let mut maximum_nodes = 0
  for wire in rows {
    guard wire.length() <= read.row_units &&
      start_result_read_wire_preflight(read, wire) is Ok(cursor) else {
      return Err(Policy)
    }
    defer @source.cancel_json_source_preflight(cursor)
    while true {
      match advance_result_read_wire_preflight(cursor, work, 4096) {
        Err(issue) => return Err(issue)
        Ok(None) => continue
        Ok(Some(nodes)) => {
          if nodes > read.max_nodes {
            return Err(Policy)
          }
          maximum_nodes = Int32::max(maximum_nodes, nodes)
          break
        }
      }
    }
  }
  Ok(maximum_nodes)
}

///|
fn[I] finish_request_result_read_wire(
  owner : ClientRequestPreparation[I],
) -> Result[Unit, ClientRequestPreparationIssue] {
  if owner.result_read is Some(read) {
    if read.wire_work is Some(work) {
      match @resources.finish_preparation_phase_work_continuation64(work) {
        Err(issue) => return Err(Work(issue))
        Ok(_) => read.wire_work = None
      }
    }
  }
  Ok(())
}
