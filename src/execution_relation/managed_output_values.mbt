///|
/// New-profile value admission without row-array canonical encoding or hashing.
/// This is provisional content evidence, not execution, retention, permission,
/// or a substitute for any required logical identity.
struct ManagedOutputValues {
  carrier_binding : @managed_carrier.Binding
  owner : @lower.BoundPrepared
  target : @pipeline.Target
  buffer : AdmittedRowBuffer
  measurement : FixedInputGuardBudget
  initial : FixedInputGuardMeasureLimits
  mut producer : FixedProducerMeasurement?
  mut managed_producer : ManagedProducerMeasurement?
  mut column_usage : Array[(Int32, Int32)]
  mut column_maxima : Array[Int32]
  mut column_nulls : Array[Int32]
  mut reference_admission : ManagedOutputReferenceAdmission
  mut reference_rows : Array[Array[Array[@admitted.ReferenceValue?]]]
  mut row_measurements : ManagedRowMeasurements?
  // Only a complete ordered copy can transfer this original occurrence.
  // No source rows, output use or physical availability are retained here.
  mut completed_projection : (Ref[Unit], @pipeline.Target, Int32, Int32)?
  mut finish_started : Bool
  mut finish_cursor : ManagedOutputFinishCursor?
  max_value_bytes : Int32
  max_rows : Int32
  mut rows : Int32
  mut open : Bool
  mut reading : Bool
  mut active_uses : Int32
  mut disposal_requested : Bool
  mut disposal_complete : Bool
  mut reclamation_steps : Int64
  mut issue : FixedInputGuardIssue?
}

///|
priv enum ManagedOutputReferenceAdmission {
  OmitReferenceRows
  CollectReferenceRows
  CollectProvenReferenceFreeRows
}

///|
priv enum ManagedOutputReferences {
  ReferenceFree
  ExactRows(Array[Array[Array[@admitted.ReferenceValue]]])
}

///|
/// Separate from the old CID-bearing receipt: no missing/dummy CID can enter an
/// old completion through this type. No data buffers or source read handles
/// escape. Opaque reference authority handles remain occurrence-scoped so a
/// later checked reader never fabricates issuer evidence from wire bytes.
struct ManagedOutputValueReceipt {
  carrier_receipt : @managed_carrier.Receipt
  owner : @lower.BoundPrepared
  target : @pipeline.Target
  schema : @schema.Schema
  rows : Int32
  usage : ValueUsage
  storage_bytes : Int64?
  row_scratch_bytes : Int64
  measured : (Int32, Int32, Int32)
  fixed_measurement : (Ref[Bool], (Int32, Int32, Int32))?
  managed_measurement : (Ref[Bool], (Int32, Int32, Int32))?
  column_usage : Array[(Int32, Int32)]
  column_maxima : Array[Int32]
  column_nulls : Array[Int32]
  references : ManagedOutputReferences
  measured_depth : Int32
  mut row_measurements : ManagedRowMeasurements?
  completed_projection : (Ref[Unit], @pipeline.Target)?
}

///|
pub(all) enum ManagedOutputValueIssue {
  Admission(CaptureIssue)
  Guard(FixedInputGuardIssue)
  Closed
  MeasurementIndexLimit
  ReferenceUnavailable(Int32, Int32)
}

///|
pub fn prepare_managed_output_values(
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
  max_rows : Int32,
  values : ValueLimits,
  max_value_bytes : Int32,
  measurement : FixedInputGuardMeasureLimits,
  working~ : GeneratedSequence? = None,
  completed_projection~ : CompletedOutput? = None,
) -> Result[ManagedOutputValues, ManagedOutputValueIssue] {
  if max_value_bytes < 0 ||
    measurement.max_work < 0 ||
    measurement.max_bytes < 0 ||
    measurement.max_nodes < 0 ||
    measurement.max_depth < 0 {
    return Err(Guard(InvalidLimits))
  }
  let preparation = match working {
    Some(generated) => {
      if !physical_equal(generated_sequence_owner(generated), owner) {
        return Err(Admission(InvalidCheckedRow))
      }
      prepare_bounded_sequence_admitted_output(
        generated, target, max_rows, values,
      )
    }
    None => prepare_admitted_output(owner, target, max_rows, values)
  }
  let output = match preparation {
    Ok(value) => value
    Err(issue) => return Err(Admission(issue))
  }
  guard prepare_managed_output_scratch(
      output.buffer.budget,
      output.buffer.schema,
    )
    is Some(reference_admission) else {
    return Err(Admission(CaptureLimit))
  }
  let carrier_binding = match @managed_carrier.prepare_binding(owner, target) {
    Ok(value) => value
    Err(_) => return Err(Admission(InvalidCheckedRow))
  }
  if @managed_carrier.binding_kind(carrier_binding) != @carrier.RelationKind {
    return Err(Admission(InvalidCheckedRow))
  }
  let projection = match completed_projection {
    None => None
    Some(source) => {
      if !physical_equal(
          @lower.sequence_owner(source.completion.sequence),
          owner,
        ) ||
        source.target != target {
        return Err(Admission(InvalidCheckedRow))
      }
      Some(
        (
          source.completion.result_identity,
          source.target,
          completed_row_count(source),
          0,
        ),
      )
    }
  }
  Ok({
    carrier_binding,
    owner,
    target,
    buffer: output.buffer,
    measurement: {
      work: measurement.max_work,
      bytes: measurement.max_bytes,
      nodes: measurement.max_nodes,
      depth: measurement.max_depth,
    },
    initial: measurement,
    producer: None,
    managed_producer: None,
    column_usage: Array::make(@schema.field_count(output.buffer.schema), (0, 0)),
    column_maxima: Array::make(@schema.field_count(output.buffer.schema), 0),
    column_nulls: Array::make(@schema.field_count(output.buffer.schema), 0),
    reference_admission,
    reference_rows: [],
    row_measurements: None,
    completed_projection: projection,
    finish_started: false,
    finish_cursor: None,
    max_value_bytes,
    max_rows,
    rows: 0,
    open: true,
    reading: false,
    active_uses: 0,
    disposal_requested: false,
    disposal_complete: false,
    reclamation_steps: 0L,
    issue: None,
  })
}

///|
pub fn cancel_managed_output_values(value : ManagedOutputValues) -> Bool {
  if !value.open {
    return false
  }
  request_managed_output_values_disposal(value)
  true
}

///|
/// Revoke the original admission buffer without performing cleanup work.
/// The existing reclamation cursor owns all subsequent bounded retirement.
pub fn request_managed_output_values_disposal(
  value : ManagedOutputValues,
) -> Unit {
  if !value.disposal_requested {
    value.buffer.reclaiming = true
  }
  value.disposal_requested = true
  value.open = false
  value.buffer.open = false
  value.completed_projection = None
}

///|
/// Retire only admission-owned scratch. A finished receipt keeps its copied
/// facts and transferred index; it remains available under its separate owner.
/// This is safe after cancellation, failed finish, or successful completion.
pub fn dispose_managed_output_values_scratch(
  value : ManagedOutputValues,
) -> Unit {
  request_managed_output_values_disposal(value)
  advance_managed_output_values_reclamation(value, 64) |> ignore
}

///|
/// Retire at most quantum private entries. Revocation and the release witness
/// are separate: a caller must retain this owner until reclamation completes.
/// This bounds reference retirement, not collector or allocator latency.
pub fn advance_managed_output_values_reclamation(
  value : ManagedOutputValues,
  quantum : Int32,
) -> Bool {
  if value.disposal_complete {
    return true
  }
  if !value.disposal_requested || quantum <= 0 {
    return false
  }
  // Revocation is immediate; destructive cleanup waits for stack ownership
  // to unwind, including callbacks within measurement and representation IO.
  if value.active_uses != 0 || value.buffer.reading {
    return false
  }
  // A reserved view/verification port also uses reading. Once every active
  // frame has returned, disposal ends that reservation as well.
  value.reading = false
  for _ in 0..<quantum {
    if value.buffer.reclaiming {
      advance_admitted_buffer_reclamation(value.buffer, 1) |> ignore
    } else if value.row_measurements is Some(index) {
      discard_managed_row_measurements(index)
      value.row_measurements = None
    } else if value.finish_cursor is Some(cursor) {
      // Partial receipt copies remain admission-owned until issuance. Scrub
      // each container root before popping it, including Native backing slots.
      if cursor.references.last() is Some(row) {
        if !row.is_empty() {
          row[row.length() - 1] = []
          row.pop() |> ignore
        } else {
          cursor.references[cursor.references.length() - 1] = []
          cursor.references.pop() |> ignore
        }
      } else if !cursor.column_usage.is_empty() {
        cursor.column_usage.pop() |> ignore
      } else if !cursor.column_maxima.is_empty() {
        cursor.column_maxima.pop() |> ignore
      } else if !cursor.column_nulls.is_empty() {
        cursor.column_nulls.pop() |> ignore
      } else {
        value.finish_cursor = None
      }
    } else if value.reference_rows.last() is Some(row) {
      if row.last() is Some(references) {
        if references.is_empty() {
          row[row.length() - 1] = []
          row.pop() |> ignore
        } else {
          // Native/Wasm backing storage can retain popped entries. Scrub
          // authority handles without fabricating a replacement reference.
          references[references.length() - 1] = None
          references.pop() |> ignore
        }
      } else {
        value.reference_rows[value.reference_rows.length() - 1] = []
        value.reference_rows.pop() |> ignore
      }
    } else if !value.column_usage.is_empty() {
      value.column_usage.pop() |> ignore
    } else if !value.column_maxima.is_empty() {
      value.column_maxima.pop() |> ignore
    } else if !value.column_nulls.is_empty() {
      value.column_nulls.pop() |> ignore
    } else {
      break
    }
    value.reclamation_steps += 1L
  }
  if value.buffer.reclaiming ||
    value.row_measurements is Some(_) ||
    value.finish_cursor is Some(_) ||
    !value.reference_rows.is_empty() ||
    !value.column_usage.is_empty() ||
    !value.column_maxima.is_empty() ||
    !value.column_nulls.is_empty() {
    return false
  }
  value.reference_rows = []
  value.column_usage = []
  value.column_maxima = []
  value.column_nulls = []
  value.producer = None
  value.managed_producer = None
  value.disposal_complete = true
  true
}

///|
/// Observe only entries retired by the original bounded reclamation cursor.
/// A changed count permits another cleanup slice, never an assumption of stop.
pub fn managed_output_values_reclamation_steps(
  value : ManagedOutputValues,
) -> Int64 {
  value.reclamation_steps
}

///|
/// Observe real released roots without driving cleanup. Active admission may
/// still hold a callback's temporary values until that frame has returned.
pub fn managed_output_values_scratch_released(
  value : ManagedOutputValues,
) -> Bool {
  !value.open &&
  value.active_uses == 0 &&
  !value.reading &&
  !value.buffer.reading &&
  value.buffer.rows.capacity() == 0 &&
  value.buffer.presence_rows.capacity() == 0 &&
  value.reference_rows.capacity() == 0 &&
  value.column_usage.capacity() == 0 &&
  value.column_maxima.capacity() == 0 &&
  value.column_nulls.capacity() == 0 &&
  value.row_measurements is None &&
  value.finish_cursor is None &&
  value.producer is None &&
  value.managed_producer is None
}

///|
fn[A] with_managed_output_scratch_use(
  value : ManagedOutputValues,
  action : () -> A,
) -> A {
  value.active_uses += 1
  let result = action()
  value.active_uses -= 1
  if value.disposal_requested {
    dispose_managed_output_values_scratch(value)
  }
  result
}

///|
pub fn managed_output_values_schema(
  value : ManagedOutputValues,
) -> @schema.Schema {
  value.buffer.schema
}

///|
pub fn managed_output_value_rows_admitted(
  stream : ManagedOutputValues,
) -> Int32 {
  stream.rows
}

///|
/// Initial value validation remains mandatory. Measurements are per top-level
/// value, not row-array JSON bytes; their measuring writer has no text/hash sink.
pub fn append_managed_output_values(
  stream : ManagedOutputValues,
  width : Int32,
  read : (Int32) -> @admitted.CheckedValue?,
) -> Result[Unit, ManagedOutputValueIssue] {
  if stream.active_uses != 0 {
    return Err(Closed)
  }
  with_managed_output_scratch_use(stream, fn() {
    append_managed_output_values_active(stream, width, read)
  })
}

///|
fn append_managed_output_values_active(
  stream : ManagedOutputValues,
  width : Int32,
  read : (Int32) -> @admitted.CheckedValue?,
) -> Result[Unit, ManagedOutputValueIssue] {
  if !stream.open || stream.reading || stream.finish_started {
    return Err(Closed)
  }
  if stream.rows >= stream.max_rows {
    cancel_managed_output_values(stream) |> ignore
    return Err(Admission(CaptureLimit))
  }
  match managed_output_row_start(stream, width) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  stream.reading = true
  let result = append_admitted_buffer_cells(stream.buffer, width, read)
  stream.reading = false
  match result {
    Err(ClosedCapture) => {
      cancel_managed_output_values(stream) |> ignore
      return Err(Closed)
    }
    Err(issue) => {
      cancel_managed_output_values(stream) |> ignore
      return Err(
        Admission(
          match issue {
            ForeignCheckedValue(_, column) =>
              ForeignCheckedValue(stream.rows, column)
            _ => issue
          },
        ),
      )
    }
    Ok(_) => ()
  }
  managed_output_row_finish(stream)
}

///|
/// Finite preservation rule for checked Local execution. Only a freshly
/// admitted table under the exact output owner, target and schema may move into
/// the managed result; numeric/row or foreign representations fall back to
/// another candidate instead of manufacturing checked cells.
pub fn append_completed_projection_managed_values(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  row : Int32,
) -> Result[Unit, ManagedOutputValueIssue] {
  if stream.active_uses != 0 {
    return Err(Closed)
  }
  let previous = stream.completed_projection
  let before = stream.rows
  let result = with_managed_output_scratch_use(stream, fn() {
    append_completed_projection_managed_values_active(stream, output, row)
  })
  retain_managed_completed_projection_row(
    stream, output, row, previous, before, result,
  )
  result
}

///|
fn append_completed_projection_managed_values_active(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  row : Int32,
) -> Result[Unit, ManagedOutputValueIssue] {
  if !stream.open ||
    stream.reading ||
    stream.finish_started ||
    !completed_output_available(output) {
    return Err(Closed)
  }
  if output.table is Some(PresenceTable(table)) {
    guard table.rows.get(row) is Some(values) &&
      physical_equal(table.owner, stream.owner) &&
      output.target == stream.target else {
      return Err(Admission(InvalidCheckedRow))
    }
    match managed_output_row_start(stream, values.cells.length()) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match append_admitted_buffer_presence(stream.buffer, values) {
      Err(issue) => {
        cancel_managed_output_values(stream) |> ignore
        return Err(Admission(issue))
      }
      Ok(_) => return managed_output_row_finish(stream)
    }
  }
  guard output.table is Some(AdmittedTable(table)) &&
    table.rows.get(row) is Some(values) &&
    physical_equal(table.owner, stream.owner) &&
    output.target == stream.target &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(stream.owner),
      stream.target,
    )
    is Some(schema) else {
    return Err(Admission(InvalidCheckedRow))
  }
  match managed_output_row_start(stream, values.length()) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match append_admitted_buffer_values(stream.buffer, schema, values) {
    Err(ClosedCapture) => {
      cancel_managed_output_values(stream) |> ignore
      Err(Closed)
    }
    Err(issue) => {
      cancel_managed_output_values(stream) |> ignore
      Err(Admission(issue))
    }
    Ok(_) => managed_output_row_finish(stream)
  }
}

///|
/// Finite Local fallback for an owned checked layout that is not already an
/// admitted-value table. The registered bridge emits and re-admits one bounded
/// row using the existing canonical value encoder and schema admission. This
/// establishes value evidence only; it does not establish a logical CID.
pub fn append_completed_projection_managed_wire(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  row : Int32,
  wire : RowWireLimits,
  decode : RetainedRowDecodeLimits,
) -> Result[Unit, ManagedOutputValueIssue] {
  if stream.active_uses != 0 {
    return Err(Closed)
  }
  let previous = stream.completed_projection
  let before = stream.rows
  let result = with_managed_output_scratch_use(stream, fn() {
    append_completed_projection_managed_wire_active(
      stream, output, row, wire, decode,
    )
  })
  retain_managed_completed_projection_row(
    stream, output, row, previous, before, result,
  )
  result
}

///|
// The existing copy operation already checked this exact source and row.
// Keep only its occurrence, and only while every appended row is the complete
// same-source ordered prefix. This is not currentness or execution authority.
fn retain_managed_completed_projection_row(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  row : Int32,
  previous : (Ref[Unit], @pipeline.Target, Int32, Int32)?,
  before : Int32,
  result : Result[Unit, ManagedOutputValueIssue],
) -> Unit {
  if result is Err(_) {
    if stream.open && stream.rows == before {
      stream.completed_projection = previous
    }
    return
  }
  let count = completed_row_count(output)
  if row != before ||
    stream.rows != before + 1 ||
    row >= count ||
    !physical_equal(
      @lower.sequence_owner(output.completion.sequence),
      stream.owner,
    ) ||
    output.target != stream.target {
    stream.completed_projection = None
    return
  }
  let same = match previous {
    None => before == 0
    Some((identity, target, rows, copied)) =>
      physical_equal(identity, output.completion.result_identity) &&
      target == output.target &&
      rows == count &&
      copied == before
  }
  stream.completed_projection = if same {
    Some((output.completion.result_identity, output.target, count, stream.rows))
  } else {
    None
  }
}

///|
fn append_completed_projection_managed_wire_active(
  stream : ManagedOutputValues,
  output : CompletedOutput,
  row : Int32,
  wire : RowWireLimits,
  decode : RetainedRowDecodeLimits,
) -> Result[Unit, ManagedOutputValueIssue] {
  if !stream.open ||
    stream.reading ||
    stream.finish_started ||
    !completed_output_matches_port(output, stream.owner, stream.target) ||
    completed_column_count(output) > wire.max_columns {
    return Err(Admission(InvalidCheckedRow))
  }
  let text = match
    completed_output_row_wire(
      output,
      row,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Admission(InvalidCheckedRow))
  }
  let values = match decode_retained_row(stream.buffer.schema, text, decode) {
    Ok(value) => value
    Err(_) => return Err(Admission(InvalidCheckedRow))
  }
  append_managed_output_values_active(stream, values.length(), column => {
    values.get(column)
  })
}

///|
fn managed_output_row_start(
  stream : ManagedOutputValues,
  width : Int32,
) -> Result[Unit, ManagedOutputValueIssue] {
  if !stream.open || stream.reading || stream.finish_started {
    return Err(Closed)
  }
  if stream.rows >= stream.max_rows {
    cancel_managed_output_values(stream) |> ignore
    return Err(Admission(CaptureLimit))
  }
  if stream.row_measurements is Some(index) &&
    width > index.max_cells - index.count {
    cancel_managed_output_values(stream) |> ignore
    return Err(MeasurementIndexLimit)
  }
  // Manual/other admission cannot inherit a previous copy's provenance.
  // The closed projection entrances restore it only after their real copy.
  stream.completed_projection = None
  Ok(())
}

///|
fn managed_output_row_finish(
  stream : ManagedOutputValues,
) -> Result[Unit, ManagedOutputValueIssue] {
  stream.reading = true
  let result = finish_managed_output_row_active(stream)
  stream.reading = false
  result
}

///|
fn finish_managed_output_row_active(
  stream : ManagedOutputValues,
) -> Result[Unit, ManagedOutputValueIssue] {
  if !stream.open {
    return Err(Closed)
  }
  let presence = stream.buffer.presence_rows.get(0)
  if stream.issue is None {
    let measured = match presence {
      Some(row) =>
        measure_input_values(
          SinglePresenceGuardRow::{ value: row, },
          stream.max_value_bytes,
          Output,
          stream.measurement,
          column_usage=stream.column_usage,
          column_maxima=stream.column_maxima,
          column_nulls=stream.column_nulls,
          row_measurements?=stream.row_measurements,
        )
      None =>
        measure_input_values(
          SingleAdmittedGuardRow::{ values: stream.buffer.rows[0], },
          stream.max_value_bytes,
          Output,
          stream.measurement,
          column_usage=stream.column_usage,
          column_maxima=stream.column_maxima,
          column_nulls=stream.column_nulls,
          row_measurements?=stream.row_measurements,
        )
    }
    match measured {
      Ok(_) => ()
      Err(issue) =>
        stream.issue = Some(
          match issue {
            Measurement(phase, _, column, detail) =>
              Measurement(phase, stream.rows, column, detail)
            ValueBytes(phase, _, column) =>
              ValueBytes(phase, stream.rows, column)
            _ => issue
          },
        )
    }
  }
  if !(stream.reference_admission is OmitReferenceRows) {
    let references : Array[Array[@admitted.ReferenceValue]] = []
    for column in 0..<@schema.field_count(stream.buffer.schema) {
      let value = match presence {
        Some(row) => row.cells[column]
        None => Some(stream.buffer.rows[0][column])
      }
      guard value is Some(value) else {
        references.push([])
        continue
      }
      match
        collect_managed_references(value, stream.buffer.budget.limits.max_nodes) {
        Some(found) => references.push(found)
        None => {
          cancel_managed_output_values(stream) |> ignore
          return Err(ReferenceUnavailable(stream.rows, column))
        }
      }
    }
    // Reference availability is a Host callback. Disposal may have retired
    // admission while the active frame still held the row and reference roots.
    if !stream.open {
      return Err(Closed)
    }
    stream.reference_rows.push(
      references.map(found => found.map(reference => Some(reference))),
    )
  }
  // Preserve the original post-measurement/current frame fence even when the
  // complete schema proof establishes that no reference callbacks can occur.
  if !stream.open {
    return Err(Closed)
  }
  // Admission keeps running after a deferred measurement failure, as in the old
  // streamed output path. No successful receipt may conceal that failure.
  stream.buffer.rows.clear()
  stream.buffer.presence_rows.clear()
  stream.rows += 1
  let budget = stream.buffer.budget
  if budget.row_scratch_start is Some(_) {
    // This changes only the next row's physical extent origin. All semantic
    // counters and the funded peak remain live; a later row also funds the
    // previous row backing under the two-largest-rows allowance.
    mark_output_scratch_start(budget)
  }
  Ok(())
}

///|
pub fn finish_managed_output_values(
  stream : ManagedOutputValues,
) -> Result[ManagedOutputValueReceipt, ManagedOutputValueIssue] {
  if stream.active_uses != 0 || stream.finish_started {
    return Err(Closed)
  }
  with_managed_output_scratch_use(stream, fn() {
    finish_managed_output_values_scoped(stream)
  })
}

///|
fn finish_managed_output_values_scoped(
  stream : ManagedOutputValues,
) -> Result[ManagedOutputValueReceipt, ManagedOutputValueIssue] {
  if !stream.open || stream.reading || stream.finish_started {
    return Err(Closed)
  }
  stream.reading = true
  let result = finish_managed_output_values_active(stream)
  // A finish attempt remains terminal even when a callback rejects its input.
  stream.open = false
  stream.buffer.open = false
  stream.reading = false
  result
}

///|
fn finish_managed_output_values_active(
  stream : ManagedOutputValues,
) -> Result[ManagedOutputValueReceipt, ManagedOutputValueIssue] {
  while true {
    let poll = match advance_managed_output_finish_active(stream, 64) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if poll.receipt is Some(receipt) {
      return Ok(receipt)
    }
  }
  Err(Closed)
}

///|
fn issue_managed_output_value_receipt(
  stream : ManagedOutputValues,
  cursor : ManagedOutputFinishCursor,
) -> Result[ManagedOutputValueReceipt, ManagedOutputValueIssue] {
  // Keep the stream open while invoking availability callbacks; reading
  // prevents reentry, and disposal can still revoke this active finish.
  if !stream.open {
    return Err(Closed)
  }
  stream.open = false
  stream.buffer.open = false
  if stream.issue is Some(issue) {
    return Err(Guard(issue))
  }
  if stream.row_measurements is Some(index) {
    let width = @schema.field_count(stream.buffer.schema)
    if (width == 0 && index.count != 0) ||
      (
        width > 0 &&
        (index.count / width != stream.rows || index.count % width != 0)
      ) {
      return Err(MeasurementIndexLimit)
    }
  }
  let budget = stream.buffer.budget
  let carrier_receipt = match
    @managed_carrier.complete_receipt(
      stream.carrier_binding,
      @managed_carrier.RelationMeasure(
        rows=stream.rows,
        columns=@schema.field_count(stream.buffer.schema),
      ),
    ) {
    Ok(value) => value
    Err(_) => return Err(Guard(InvalidLayout))
  }
  let receipt : ManagedOutputValueReceipt = {
    carrier_receipt,
    owner: stream.owner,
    target: stream.target,
    schema: stream.buffer.schema,
    rows: stream.rows,
    usage: { nodes: budget.nodes, text_bytes: budget.text, work: budget.work, },
    storage_bytes: measured_output_retention_bytes(
      budget,
      budget.nodes,
      budget.text,
    ),
    row_scratch_bytes: budget.retention_funded,
    measured: (
      stream.initial.max_work - stream.measurement.work,
      stream.initial.max_bytes - stream.measurement.bytes,
      stream.initial.max_nodes - stream.measurement.nodes,
    ),
    fixed_measurement: cursor.fixed_measurement,
    managed_measurement: cursor.managed_measurement,
    column_usage: cursor.column_usage,
    column_maxima: cursor.column_maxima,
    column_nulls: cursor.column_nulls,
    references: match stream.reference_admission {
      OmitReferenceRows => ReferenceFree
      CollectReferenceRows | CollectProvenReferenceFreeRows =>
        ExactRows(cursor.references)
    },
    measured_depth: stream.measurement.depth,
    row_measurements: stream.row_measurements,
    completed_projection: stream.completed_projection.bind(tuple => {
      let (identity, target, count, copied) = tuple
      if count == stream.rows && copied == stream.rows {
        Some((identity, target))
      } else {
        None
      }
    }),
  }
  // The receipt now owns the index. Later admission-scratch disposal must not
  // revoke or clear the separately retained successful output.
  stream.row_measurements = None
  stream.completed_projection = None
  stream.finish_cursor = None
  Ok(receipt)
}

///|
/// Preserve only opaque authority handles while the ordinary row buffer is
/// still available. Traversal is bounded by the already-admitted value limit.
fn collect_managed_references(
  value : @admitted.Value,
  max_nodes : Int32,
) -> Array[@admitted.ReferenceValue]? {
  let pending = [value]
  let references = []
  let mut remaining = max_nodes
  while pending.pop() is Some(current) {
    if remaining == 0 {
      return None
    }
    remaining -= 1
    match current {
      @admitted.Reference(reference) => {
        if !@admitted.reference_available(reference) {
          return None
        }
        references.push(reference)
      }
      @admitted.Array(values) =>
        for index = @admitted.element_count(values) - 1
            index >= 0
            index = index - 1 {
          pending.push(@admitted.element_at(values, index).unwrap())
        }
      @admitted.Object(values) =>
        for index = @admitted.element_count(values) - 1
            index >= 0
            index = index - 1 {
          pending.push(@admitted.element_at(values, index).unwrap().1)
        }
      @admitted.Null
      | @admitted.Boolean(_)
      | @admitted.Number(_)
      | @admitted.Text(_)
      | @admitted.Date(_)
      | @admitted.Timestamp(_)
      | @admitted.Decimal(_)
      | @admitted.Signed64(_)
      | @admitted.Binary(_)
      | @admitted.Vector(_) => ()
      @admitted.JsonData(_) => ()
    }
  }
  Some(references)
}

///|
/// Transfer one fully measured fixed-input session into output admission. The
/// output consumes the same remaining ledger, not a fresh allowance. No source
/// handles escape in the resulting receipt; this is still not completion proof.
pub fn prepare_fixed_managed_output_values(
  producer : FixedProducerMeasurement,
  values : ValueLimits,
) -> Result[ManagedOutputValues, ManagedOutputValueIssue] {
  if !producer.open ||
    producer.scanning_input ||
    producer.next_input != producer.inputs.length() {
    return Err(Guard(ForeignInput))
  }
  for input in producer.inputs {
    if !fixed_relation_read_available(input) {
      return Err(Guard(ForeignInput))
    }
  }
  let stream = match
    prepare_managed_output_values(
      fixed_relation_read_receiver(producer.inputs[0]),
      producer.target,
      producer.max_rows,
      values,
      producer.max_value_bytes,
      {
        max_work: producer.budget.work,
        max_bytes: producer.budget.bytes,
        max_nodes: producer.budget.nodes,
        max_depth: producer.budget.depth,
      },
    ) {
    Ok(stream) => stream
    Err(issue) => return Err(issue)
  }
  producer.open = false
  Ok({ ..stream, measurement: producer.budget, producer: Some(producer), })
}

///|
pub fn managed_output_value_fixed_measurement_matches(
  receipt : ManagedOutputValueReceipt,
  producer : FixedProducerMeasurement,
) -> Bool {
  guard receipt.fixed_measurement is Some((identity, _)) &&
    physical_equal(identity, producer.identity) &&
    identity.val &&
    !producer.open else {
    return false
  }
  for input in producer.inputs {
    if !fixed_relation_read_available(input) {
      return false
    }
  }
  true
}

///|
/// Total input plus output measurement, present only for a transferred session.
pub fn managed_output_value_fixed_measurement_usage(
  receipt : ManagedOutputValueReceipt,
) -> (Int32, Int32, Int32)? {
  receipt.fixed_measurement.map(pair => pair.1)
}

///|
pub fn managed_output_value_receipt_matches(
  receipt : ManagedOutputValueReceipt,
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
) -> Bool {
  physical_equal(receipt.owner, owner) && receipt.target == target
}

///|
pub fn managed_output_value_row_count(
  receipt : ManagedOutputValueReceipt,
) -> Int32 {
  receipt.rows
}

///|
pub fn managed_output_value_schema(
  receipt : ManagedOutputValueReceipt,
) -> @schema.Schema {
  receipt.schema
}

///|
/// Return the same output backing estimate used during original retention.
pub fn managed_output_value_storage_bytes(
  receipt : ManagedOutputValueReceipt,
) -> Int64? {
  receipt.storage_bytes
}

///|
pub fn managed_output_value_usage(
  receipt : ManagedOutputValueReceipt,
) -> ValueUsage {
  receipt.usage
}

///|
pub fn managed_output_value_measurement(
  receipt : ManagedOutputValueReceipt,
) -> (Int32, Int32, Int32) {
  receipt.measured
}

///|
/// Only local finite reclamation is runnable; a live reader remains a blocker.
/// Observation grants no release and does not advance the original cursor.
pub fn managed_output_values_reclamation_runnable(
  value : ManagedOutputValues,
) -> Bool {
  value.disposal_requested &&
  !value.disposal_complete &&
  value.active_uses == 0 &&
  !value.buffer.reading
}

///|
// JSON object punctuation plus a conservative escape bound for actual field
// names. Cell sizes come from the original successful measurement, not policy.
fn measured_row_wire_add(
  total : Int32,
  name : String,
  cell : Int32,
  maximum : Int32,
) -> Int32? {
  if total < 0 || cell < 0 || maximum < total {
    return None
  }
  let bytes = total.to_int64() +
    4L +
    name.length().to_int64() * 6L +
    cell.to_int64()
  if bytes > maximum.to_int64() {
    None
  } else {
    Some(bytes.to_int())
  }
}

///|
/// Bound one physical batch from the SAME admitted values and optional checked
/// Result projection. Uses cached column maxima, never rescans rows or issues
/// permission. Projection duplicates and renamed fields are counted separately.
pub fn managed_output_value_row_wire_bound(
  receipt : ManagedOutputValueReceipt,
  result : ManagedResultOccurrence?,
  max_columns : Int32,
  max_bytes : Int32,
) -> Int32? {
  if max_columns < 0 ||
    max_bytes < 3 ||
    receipt.column_maxima.length() != @schema.field_count(receipt.schema) {
    return None
  }
  let schema = match result {
    None => receipt.schema
    Some(occurrence) => {
      if !physical_equal(occurrence.owner, receipt.owner) ||
        @results.port_target(occurrence.port) != receipt.target {
        return None
      }
      @results.port_schema(occurrence.port)
    }
  }
  if @schema.field_count(schema) > max_columns {
    return None
  }
  if receipt.rows == 0 {
    return Some(3)
  }
  let width = @schema.field_count(schema)
  if result is Some(occurrence) &&
    @results.port_projection_count(occurrence.port) != width {
    return None
  }
  let mut total = 3
  for column in 0..<width {
    // Sum checked occurrences in publication order. Only the source
    // position indexes the canonical receipt, even for repeated inputs.
    let (name, position) = match result {
      None => {
        guard @schema.field_reference_name_at(schema, column) is Some(name) else {
          return None
        }
        (name, column)
      }
      Some(occurrence) => {
        guard @results.port_projection_field_at(occurrence.port, column)
          is Some(field) &&
          managed_typed_schema_column(
            receipt.schema,
            @schema.reference_name(field.input),
          )
          is Some(position) else {
          return None
        }
        (@schema.reference_name(field.output), position)
      }
    }
    guard measured_row_wire_add(
        total,
        name,
        receipt.column_maxima[position],
        max_bytes,
      )
      is Some(next) else {
      return None
    }
    total = next
  }
  Some(total)
}
