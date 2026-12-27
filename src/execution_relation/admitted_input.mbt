///|
/// Bounded row-layout import of values already admitted under the exact input
/// field contracts. This owns its row containers, not acquisition authority.
struct AdmittedInput {
  owner : @lower.BoundPrepared
  input_index : Int32
  buffer : AdmittedRowBuffer
  mut wire_fold : AdmittedInputWire?
  mut widest_row_nodes : Int32
}

///|
priv enum AdmittedInputWire {
  EncodingWire(CapturedRelationWireFold)
  MeasuredWire(CapturedRelationWireFacts)
}

///|
priv struct AdmittedRowBuffer {
  schema : @schema.Schema
  max_rows : Int32
  budget : ValueBudget
  mut rows : Array[Array[@admitted.Value]]
  mut presence_rows : Array[AdmittedRelationRow]
  mut open : Bool
  mut reading : Bool
  mut reclaiming : Bool
  mut deferred_reclamation : Bool
  mut columns : FixedArray[(@contract.Contract, Int32)]?
}

///|
// The immutable schema owns the validated spelling and exact contract.
// A negative size preserves a refusal at this column, never a free name.
fn prepare_admitted_columns(
  schema : @schema.Schema,
) -> FixedArray[(@contract.Contract, Int32)] {
  FixedArray::makei(@schema.field_count(schema), index => {
    let field = @schema.field_at(schema, index).unwrap()
    let name = @schema.reference_name(field.name)
    let size = @scalar.admit_utf8_length(name, 2147483647).unwrap_or(-1)
    (field.contract, size)
  })
}

///|
// Same debit as charge_text(accounted=true), at the original point of use.
fn charge_admitted_name(budget : ValueBudget, size : Int32) -> Bool {
  if size < 0 ||
    size > budget.limits.max_text_bytes - budget.text ||
    size > remaining_value_work(budget) {
    return false
  }
  budget.text += size
  budget.work += size
  budget.storage_text += size
  true
}

///|
pub fn prepare_admitted_input(
  owner : @lower.BoundPrepared,
  input_index : Int32,
  max_rows : Int32,
  limits : ValueLimits,
  funded_columns~ : Bool = false,
) -> Result[AdmittedInput, CaptureIssue] {
  if max_rows < 0 {
    return Err(InvalidCaptureLimits)
  }
  let budget = match value_budget(limits) {
    Ok(budget) => budget
    Err(issue) => return Err(issue)
  }
  let prepared = @lower.bound_preparation(owner)
  guard @lower.input_id(prepared, input_index) is Some(_) &&
    @lower.preparation_input_schema(prepared, input_index) is Some(schema) else {
    return Err(NotRelationInput)
  }
  if @schema.has_qualified_fields(schema) {
    return Err(ScopedInputNotImplemented)
  }
  Ok({
    owner,
    input_index,
    wire_fold: None,
    widest_row_nodes: 0,
    buffer: {
      schema,
      max_rows,
      budget,
      rows: [],
      presence_rows: [],
      open: true,
      reading: false,
      reclaiming: false,
      columns: if funded_columns {
        Some(prepare_admitted_columns(schema))
      } else {
        None
      },
      deferred_reclamation: false,
    },
  })
}

///|
/// Cancel only an open import; never clear storage already handed to a capture.
pub fn cancel_admitted_input(input : AdmittedInput) -> Bool {
  discard_admitted_input_wire_fold(input)
  cancel_admitted_buffer(input.buffer)
}

///|
fn cancel_admitted_buffer(input : AdmittedRowBuffer) -> Bool {
  if !input.open && !input.reclaiming {
    return false
  }
  // Preserve the existing synchronous API's immediate logical cancellation.
  // Bounded kernels must use sliced reclamation, not this convenience API.
  input.open = false
  input.columns = None
  input.rows.clear()
  input.presence_rows.clear()
  input.rows = []
  input.presence_rows = []
  input.reclaiming = false
  true
}

///|
fn revoke_admitted_buffer(input : AdmittedRowBuffer) -> Unit {
  if input.deferred_reclamation {
    input.open = false
    input.reclaiming = true
  } else {
    cancel_admitted_buffer(input) |> ignore
  }
}

///|
/// Remove only private row-container references. Immutable cell payloads can
/// be shared with inputs; neither those values nor sealed output are mutated.
/// Overwrite before pop because non-JS arrays retain references in unused slots.
fn advance_admitted_buffer_reclamation(
  input : AdmittedRowBuffer,
  quantum : Int32,
) -> Bool {
  advance_admitted_buffer_reclamation_counted(input, quantum).0
}

///|
// Count actual private reference removals, never cleanup calls or Compute work.
fn advance_admitted_buffer_reclamation_counted(
  input : AdmittedRowBuffer,
  quantum : Int32,
) -> (Bool, Int32) {
  if !input.open && !input.reclaiming {
    return (true, 0)
  }
  if quantum <= 0 {
    return (false, 0)
  }
  input.open = false
  input.reclaiming = true
  let mut removed = 0
  for _ in 0..<quantum {
    if input.rows.last() is Some(row) {
      if row.is_empty() {
        input.rows[input.rows.length() - 1] = []
        input.rows.pop() |> ignore
      } else {
        row[row.length() - 1] = @admitted.null_value()
        row.pop() |> ignore
      }
    } else if input.presence_rows.last() is Some(row) {
      if row.cells.is_empty() {
        input.presence_rows[input.presence_rows.length() - 1] = {
          ..row,
          cells: [],
        }
        input.presence_rows.pop() |> ignore
      } else {
        row.cells[row.cells.length() - 1] = None
        row.cells.pop() |> ignore
      }
    } else {
      break
    }
    removed += 1
  }
  if !input.rows.is_empty() || !input.presence_rows.is_empty() {
    return (false, removed)
  }
  // Empty logical arrays still own backing storage on Native/Wasm. Detach it
  // after every original row and cell reference has been individually removed.
  input.rows = []
  input.presence_rows = []
  input.columns = None
  input.reclaiming = false
  (true, removed)
}

///|
pub fn append_admitted_input(
  input : AdmittedInput,
  supplied : Array[@admitted.CheckedValue],
  fund~ : ((Int64) -> Bool)? = None,
  wire_current~ : (() -> Bool)? = None,
) -> Result[Unit, CaptureIssue] {
  let before = input.buffer.budget.nodes
  let appended = append_admitted_buffer(input.buffer, supplied, fund~)
  if appended is Ok(_) {
    input.widest_row_nodes = Int32::max(
      input.widest_row_nodes,
      input.buffer.budget.nodes - before,
    )
  }
  if input.wire_fold is Some(EncodingWire(fold)) {
    if appended is Err(_) ||
      !append_captured_relation_wire_fold(
        fold,
        input.buffer.rows.last().unwrap()[:],
        current=wire_current,
      ) {
      let stopped = fold.state is StoppedFold
      discard_admitted_input_wire_fold(input)
      if stopped {
        cancel_admitted_buffer(input.buffer) |> ignore
        return Err(ClosedCapture)
      }
    }
  }
  appended
}

///|
fn append_admitted_buffer(
  input : AdmittedRowBuffer,
  supplied : Array[@admitted.CheckedValue],
  fund~ : ((Int64) -> Bool)? = None,
) -> Result[Unit, CaptureIssue] {
  append_admitted_buffer_cells(
    input,
    supplied.length(),
    column => supplied.get(column),
    fund~,
  )
}

///|
fn append_admitted_buffer_cells(
  input : AdmittedRowBuffer,
  width : Int32,
  read : (Int32) -> @admitted.CheckedValue?,
  fund~ : ((Int64) -> Bool)? = None,
) -> Result[Unit, CaptureIssue] {
  if !input.open || input.reading {
    return Err(ClosedCapture)
  }
  if !@schema.all_fields_required(input.schema) {
    revoke_admitted_buffer(input)
    return Err(ConditionalInputRequiresPresence)
  }
  input.reading = true
  let result = append_admitted_row(input, width, read, fund~)
  input.reading = false
  if result is Err(_) {
    revoke_admitted_buffer(input)
  }
  result
}

///|
/// Preserve already-admitted immutable values only when their complete source
/// schema is the exact destination schema. This is a finite representation
/// preservation rule, not a general way to attach contracts to raw values.
fn append_admitted_buffer_values(
  input : AdmittedRowBuffer,
  source : @schema.Schema,
  values : Array[@admitted.Value],
) -> Result[Unit, CaptureIssue] {
  if !physical_equal(input.schema, source) || !input.open || input.reading {
    return Err(InvalidCheckedRow)
  }
  let width = @schema.field_count(input.schema)
  if values.length() != width {
    return Err(InvalidCheckedRow)
  }
  let budget = input.budget
  if input.rows.length() >= input.max_rows ||
    !charge_node(budget, 1, storage=Some(estimated_row_storage_bytes(width))) ||
    width > budget.limits.max_nodes - budget.nodes {
    return Err(CaptureLimit)
  }
  let columns = input.columns
  let row = []
  for column in 0..<width {
    let value = values[column]
    let charged = match columns {
      Some(layout) => charge_admitted_name(budget, layout[column].1)
      None => {
        let field = @schema.field_at(input.schema, column).unwrap()
        charge_text(budget, @schema.reference_name(field.name), accounted=true)
      }
    }
    if !charged || !measure(value, 2, budget) {
      return Err(CaptureLimit)
    }
    row.push(value)
  }
  if !input.open {
    return Err(ClosedCapture)
  }
  if !fund_output_retention(budget, budget.nodes, budget.text) || !input.open {
    return Err(CaptureLimit)
  }
  input.rows.push(row)
  Ok(())
}

///|
fn append_admitted_row(
  input : AdmittedRowBuffer,
  supplied_width : Int32,
  read : (Int32) -> @admitted.CheckedValue?,
  fund~ : ((Int64) -> Bool)? = None,
) -> Result[Unit, CaptureIssue] {
  let width = @schema.field_count(input.schema)
  if supplied_width != width {
    return Err(InvalidCheckedRow)
  }
  let budget = input.budget
  if input.rows.length() >= input.max_rows ||
    !charge_node(budget, 1, storage=Some(estimated_row_storage_bytes(width))) ||
    width > budget.limits.max_nodes - budget.nodes {
    return Err(CaptureLimit)
  }
  let columns = input.columns
  let row = []
  for column in 0..<width {
    guard read(column) is Some(checked) else { return Err(InvalidCheckedRow) }
    if !input.open {
      return Err(ClosedCapture)
    }
    // No re-admission or equality/CID-based substitution. The producer must
    // use the exact schema contracts of this preparation when admitting cells.
    let charged = match columns {
      Some(layout) => {
        let field = layout[column]
        if !physical_equal(field.0, checked.contract) {
          return Err(ForeignCheckedValue(input.rows.length(), column))
        }
        charge_admitted_name(budget, field.1)
      }
      None => {
        let field = @schema.field_at(input.schema, column).unwrap()
        if !physical_equal(field.contract, checked.contract) {
          return Err(ForeignCheckedValue(input.rows.length(), column))
        }
        charge_text(budget, @schema.reference_name(field.name), accounted=true)
      }
    }
    if !charged || !measure(checked.value, 2, budget) {
      return Err(CaptureLimit)
    }
    row.push(checked.value)
  }
  // Reference measurement can revoke this buffer through its Host callback.
  // A retired row must not request more funding before its commit is refused.
  if !input.open {
    return Err(ClosedCapture)
  }
  if fund is Some(reserve) {
    guard measured_output_retention_bytes(budget, budget.nodes, budget.text)
      is Some(bytes) &&
      reserve(bytes) else {
      return Err(CaptureLimit)
    }
  }
  if !fund_output_retention(budget, budget.nodes, budget.text) || !input.open {
    return Err(CaptureLimit)
  }
  input.rows.push(row)
  Ok(())
}

///|
/// Borrow the dense input's existing admission measurements after a page
/// constructor returns. The caller still owns the original input reservation.
pub fn admitted_input_retained_geometry(
  input : AdmittedInput,
) -> (Int64, Int32)? {
  let buffer = input.buffer
  guard buffer.open &&
    !buffer.reading &&
    @schema.all_fields_required(buffer.schema) else {
    return None
  }
  let budget = buffer.budget
  measured_output_retention_bytes(budget, budget.nodes, budget.text).map(bytes => {
    (bytes, input.widest_row_nodes)
  })
}

///|
/// Seal once. Nested immutable values are shared; row containers cannot escape
/// before success. This is supplied input, not completed Compute or observation.
pub fn finish_admitted_input(
  input : AdmittedInput,
) -> Result[CapturedRows, CaptureIssue] {
  let buffer = input.buffer
  if !buffer.open || buffer.reading {
    return Err(ClosedCapture)
  }
  buffer.open = false
  buffer.columns = None
  let wire_facts = match input.wire_fold {
    Some(MeasuredWire(facts)) if facts.logical.rows == buffer.rows.length() =>
      Some(facts)
    _ => None
  }
  input.wire_fold = None
  Ok({
    owner: input.owner,
    origin: SuppliedInput(input.input_index),
    schema: buffer.schema,
    rows: buffer.rows,
    presence_rows: buffer.presence_rows,
    wire_facts,
    usage: {
      nodes: buffer.budget.nodes,
      text_bytes: buffer.budget.text,
      work: buffer.budget.work,
    },
  })
}

///|
/// Seal the same unpublished input in an explicitly supplied original-row
/// order. Validate the complete permutation before touching either buffer;
/// immutable Values, original owner, schema, presence and consumed work stay
/// unchanged. The caller backs the two outer arrays and validation bitmap
/// before entry. No row admission, authorization or logical hashing is repeated.
pub fn finish_ordered_admitted_input(
  input : AdmittedInput,
  order : Array[Int32],
) -> Result[CapturedRows, CaptureIssue] {
  let buffer = input.buffer
  if !buffer.open || buffer.reading {
    return Err(ClosedCapture)
  }
  let present = !buffer.presence_rows.is_empty()
  let count = if present {
    buffer.presence_rows.length()
  } else {
    buffer.rows.length()
  }
  if order.length() != count {
    return Err(InvalidCheckedRow)
  }
  let seen = Array::make(count, false)
  for index in order {
    if index < 0 || index >= count || seen[index] {
      return Err(InvalidCheckedRow)
    }
    seen[index] = true
  }
  discard_admitted_input_wire_fold(input)
  if present {
    buffer.presence_rows = order.map(index => buffer.presence_rows[index])
  } else {
    buffer.rows = order.map(index => buffer.rows[index])
  }
  finish_admitted_input(input)
}

///|
/// Import immutable presence-bearing rows only under the exact prepared input
/// schema. Cumulative resource limits and cancellation stay with this buffer.
pub fn append_admitted_input_presence(
  input : AdmittedInput,
  row : AdmittedRelationRow,
) -> Result[Unit, CaptureIssue] {
  append_admitted_buffer_presence(input.buffer, row)
}

///|
fn append_admitted_buffer_presence(
  buffer : AdmittedRowBuffer,
  row : AdmittedRelationRow,
) -> Result[Unit, CaptureIssue] {
  if !buffer.open || buffer.reading {
    return Err(ClosedCapture)
  }
  if @schema.all_fields_required(buffer.schema) ||
    !physical_equal(buffer.schema, row.schema) {
    revoke_admitted_buffer(buffer)
    return Err(InvalidCheckedRow)
  }
  if buffer.presence_rows.length() >= buffer.max_rows {
    revoke_admitted_buffer(buffer)
    return Err(CaptureLimit)
  }
  let budget = buffer.budget
  let copied = match
    copy_relation_row(row, {
      max_nodes: budget.limits.max_nodes - budget.nodes,
      max_text_bytes: budget.limits.max_text_bytes - budget.text,
      max_work: remaining_value_work(budget),
      max_depth: budget.limits.max_depth,
    }) {
    Ok(copied) => copied
    Err(_) => {
      revoke_admitted_buffer(buffer)
      return Err(CaptureLimit)
    }
  }
  budget.nodes += copied.usage.nodes
  budget.text += copied.usage.text_bytes
  budget.work += copied.usage.work
  if !fund_output_retention(budget, budget.nodes, budget.text) || !buffer.open {
    return Err(CaptureLimit)
  }
  buffer.presence_rows.push(copied)
  Ok(())
}

///|
/// Use only the caller's already funded transient space for the same admitted
/// input. A byte/depth or shape that cannot be folded uses the ordinary scan.
pub fn start_admitted_input_wire_fold(
  input : AdmittedInput,
  limits : RowWireLimits,
  key_workspace~ : Int64,
) -> Unit {
  let buffer = input.buffer
  if !buffer.open ||
    buffer.reading ||
    !buffer.rows.is_empty() ||
    input.wire_fold is Some(_) ||
    !@schema.all_fields_required(buffer.schema) {
    return
  }
  let width = @schema.field_count(buffer.schema)
  if width > (IDENTITY_SCAN_MAX_STEPS_PER_TURN - 2) / 4 {
    return
  }
  let names = Array::makei(width, column => {
    @schema.field_reference_name(
      @schema.field_at(buffer.schema, column).unwrap(),
    )
  })
  if names.any(name => name.length() > 64) {
    return
  }
  input.wire_fold = start_captured_relation_wire_fold(
      names,
      limits,
      key_workspace~,
    )
    .to_option()
    .map(fold => EncodingWire(fold))
}

///|
/// Cancel provisional encoding only. The original input owner and row cleanup
/// still control the underlying values.
pub fn discard_admitted_input_wire_fold(input : AdmittedInput) -> Unit {
  if input.wire_fold is Some(EncodingWire(fold)) {
    cancel_captured_relation_wire_fold(fold)
  }
  input.wire_fold = None
}

///|
/// Release the hash cursors before the enclosing document needs indexed
/// envelope validation. Only fixed-size facts survive on this input.
pub fn seal_admitted_input_wire_fold(input : AdmittedInput) -> Unit {
  if input.wire_fold is Some(EncodingWire(fold)) {
    input.wire_fold = finish_captured_relation_wire_fold(fold)
      .to_option()
      .map(facts => MeasuredWire(facts))
  }
}

///|
/// The fixed canonical digest and scalar measurements are the
/// only folded data kept after the writer and seal return.
pub fn admitted_input_wire_facts_retained_bytes(input : AdmittedInput) -> Int64 {
  if input.wire_fold is Some(MeasuredWire(_)) {
    preparation_representation_cost({
      record_headers: 5L,
      reference_slots: 9L,
      scalar_words: 14L,
      owned_utf16_units: 71L,
      owned_wire_bytes: 0L,
    }).unwrap()
  } else {
    0L
  }
}
