///|
/// Metadata for an authenticated retained Content output. This grants neither
/// generation success nor receiving custody: only retained readmission may
/// use it with the original descriptor and verified immutable Store proof.
pub fn prepare_retained_serialization_completion(
  generated : GeneratedSequence,
  barrier : @lower.PreparedSerialization,
) -> CompletionPreparation? {
  serialization_completion_preparation(
    generated.contracts,
    generated.sequence,
    barrier,
  )
}

///|
/// Bind the completion metadata to the checked serialization operation.
fn serialization_completion_preparation(
  contracts : RegisteredRelationContracts,
  sequence : @lower.PreparedSequence,
  barrier : @lower.PreparedSerialization,
) -> CompletionPreparation? {
  let owner = @lower.serialization_owner(barrier)
  let step = @lower.serialization_step(barrier)
  guard physical_equal(@lower.sequence_owner(sequence), owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.serialization_matches_node(barrier, node) else {
    return None
  }
  Some({
    contracts,
    sequence,
    retained_ids: [@lower.node_id(node)],
    input_origins: operation_completion_input_origins(owner, step),
    selected_step: Some(step),
    selected_terminal_step: Some(step),
    serialization_output: Some(step),
  })
}

///|
/// Select the checked serialization output contract from its actual completed
/// input. Like the Infer completion preparation, this grants no success or Ref
/// authority; the installed common generation/issuance verifier must supply it.
pub fn prepare_serialization_completion(
  input : CompletedOutput,
  barrier : @lower.PreparedSerialization,
) -> CompletionPreparation? {
  checked_serialization_completion(input, barrier).to_option()
}

///|
fn checked_serialization_completion(
  input : CompletedOutput,
  barrier : @lower.PreparedSerialization,
) -> Result[CompletionPreparation, ClientSerializationInputIssue] {
  let owner = @lower.serialization_owner(barrier)
  let step = @lower.serialization_step(barrier)
  let original = input.completion
  let sorted = @lower.serialization_requires_sort(barrier)
  let exact_input = if sorted {
    completed_output_matches_serialization_sort(input, barrier) &&
    @lower.sequence_count(original.sequence) == step + 1
  } else {
    completed_output_matches_port(
      input,
      owner,
      @pipeline.serialization_order_input(@lower.serialization_order(barrier)),
    )
  }
  if !exact_input {
    return Err(if sorted { InputOrderUnfulfilled } else { ForeignInput })
  }
  guard !original.readmitted else { return Err(ForeignInput) }
  guard serialization_completion_preparation(
      original.contracts,
      original.sequence,
      barrier,
    )
    is Some(preparation) else {
    return Err(ForeignInput)
  }
  Ok(preparation)
}

///|
/// The order and receiving columns of the same live Relation used by SERIALIZE.
/// A checked producer loan stays a Reader of its original completion.
struct SerializationInputRead {
  barrier : @lower.PreparedSerialization
  output : CompletedOutput
  producer : ProducerRead?
  rows : CompletedExportRows?
  preparation : CompletionPreparation
}

///|
pub fn SerializationInputRead::matches(
  self : Self,
  barrier : @lower.PreparedSerialization,
) -> Bool {
  physical_equal(self.barrier, barrier)
}

///|
pub fn SerializationInputRead::output(self : Self) -> CompletedOutput {
  self.output
}

///|
pub fn SerializationInputRead::available(self : Self) -> Bool {
  match self.producer {
    Some(read) => producer_read_available(read)
    None => completed_output_available(self.output)
  }
}

///|
pub fn SerializationInputRead::row_count(self : Self) -> Int32? {
  self.rows.map(rows => IndexedRows::row_count(rows))
}

///|
pub fn SerializationInputRead::completion(
  self : Self,
) -> CompletionPreparation? {
  if self.available() {
    Some(self.preparation)
  } else {
    None
  }
}

///|
pub fn SerializationInputRead::producer(self : Self) -> ProducerRead? {
  self.producer
}

///|
/// Keep the current checked completion together with its input.
pub fn prepare_serialization_input_read(
  barrier : @lower.PreparedSerialization,
  input : CompletedOutput,
) -> Result[SerializationInputRead, ClientSerializationInputIssue] {
  if !completed_output_available(input) {
    return Err(InputUnavailable)
  }
  checked_serialization_completion(input, barrier).map(preparation => {
    barrier,
    output: input,
    producer: None,
    rows: input.table.map(_ => completed_output_export_rows(input)),
    preparation,
  })
}

///|
/// Lend PRESERVE ORDER the actual Reader chosen by the checked Task. Its
/// completed producer may belong to another Unit. The receiver's checked
/// sequence owns the resulting Content metadata.
pub fn borrow_serialization_input_read(
  barrier : @lower.PreparedSerialization,
  read : ProducerRead,
  receiver : GeneratedSequence,
) -> SerializationInputRead? {
  let owner = @lower.serialization_owner(barrier)
  let step = @lower.serialization_step(barrier)
  guard !@lower.serialization_requires_sort(barrier) &&
    producer_read_matches_operation_input(read, owner, step, 0) &&
    generated_sequence_step_count(receiver) == 1 &&
    generated_sequence_step_at(receiver, 0)
    is Some(@lower.SerializationBoundary(actual)) &&
    actual == step &&
    prepare_retained_serialization_completion(receiver, barrier)
    is Some(preparation) else {
    return None
  }
  Some({
    barrier,
    output: read.bound.output,
    producer: Some(read),
    rows: serialization_producer_export_rows(read),
    preparation,
  })
}

///|
fn serialization_producer_export_rows(
  read : ProducerRead,
) -> CompletedExportRows? {
  guard read.bound.output.table is Some(table) else { return None }
  Some({
    table,
    schema: read.schema,
    names: Array::makei(@schema.field_count(read.schema), index => {
      @schema.reference_name(@schema.field_at(read.schema, index).unwrap().name)
    }),
    columns: Some(read.columns),
    rows: None,
  })
}

///|
/// Read a checked coordinate of the same Relation used by the meter and the
/// identity writer. An absent conditional value differs from NULL and failure.
pub fn SerializationInputRead::cell(
  self : Self,
  row : Int32,
  column : Int32,
) -> Result[Value?, RelationPresenceIssue] {
  if !self.available() {
    return Err(Unavailable)
  }
  guard self.rows is Some(rows) else { return Err(InvalidLayout) }
  serialization_export_cell(rows, row, column)
}

///|
fn serialization_export_cell(
  rows : CompletedExportRows,
  row : Int32,
  column : Int32,
) -> Result[Value?, RelationPresenceIssue] {
  guard row >= 0 &&
    row < IndexedRows::row_count(rows) &&
    column >= 0 &&
    column < IndexedRows::row_width(rows, row) &&
    @schema.field_at(rows.schema, column) is Some(field) else {
    return Err(InvalidLayout)
  }
  if field.presence != @schema.Required &&
    !completed_table_has_presence(rows.table) {
    return Err(InvalidLayout)
  }
  if IndexedRows::cell_present(rows, row, column) {
    Ok(Some(IndexedRows::read_cell(rows, row, column)))
  } else if field.presence == @schema.Required {
    Err(RequiredFieldMissing(column))
  } else {
    Ok(None)
  }
}

///|
struct CompletedSerializationMeasure {
  input : SerializationInputRead
  budget : ValueBudget
  workspace : RowWorkspace
  mut row : Int32
  mut column : Int32
  mut name_position : Int32?
  mut cell : SteppedValueMeasure?
}

///|
pub fn SerializationInputRead::measure(
  self : Self,
  limits : ValueLimits,
) -> Result[CompletedSerializationMeasure, CaptureIssue] {
  if !self.available() {
    return Err(ClosedCapture)
  }
  guard self.rows is Some(_) || self.output.representation is Some(_) else {
    return Err(NotRelationOutput)
  }
  let depth = limits.max_depth
  if depth < 0 || depth > (2147483647 - 4) / 2 {
    return Err(InvalidCaptureLimits)
  }
  value_budget(limits).map(budget => {
    input: self,
    budget,
    workspace: row_workspace(2 * depth + 4),
    row: 0,
    column: -1,
    name_position: None,
    cell: None,
  })
}

///|
struct CompletedSerializationGeometry {
  input : SerializationInputRead
  usage : ValueUsage
  wire_nodes : Int64
}

///|
pub fn completed_serialization_geometry_usage(
  geometry : CompletedSerializationGeometry,
  original : CompletedOutput,
) -> (ValueUsage, Int64)? {
  let input = geometry.input
  guard input.producer is None && physical_equal(input.output, original) else {
    return None
  }
  input.geometry_usage(geometry)
}

///|
pub fn SerializationInputRead::geometry_usage(
  self : Self,
  geometry : CompletedSerializationGeometry,
) -> (ValueUsage, Int64)? {
  guard physical_equal(geometry.input, self) && self.available() else {
    return None
  }
  Some((geometry.usage, geometry.wire_nodes))
}

///|
/// One finite chunk of the original output measure. Cached physical receipts
/// need no cell traversal. Otherwise each turn advances a row, field name or
/// value frame under the original work and depth ceilings.
pub fn advance_completed_serialization_measure(
  cursor : CompletedSerializationMeasure,
  quantum : Int32,
) -> (Result[CompletedSerializationGeometry?, CaptureIssue], Int32) {
  let input = cursor.input
  let budget = cursor.budget
  if quantum <= 0 {
    return (Err(InvalidCaptureLimits), 0)
  }
  if !input.available() {
    return (Err(ClosedCapture), 0)
  }
  if input.output.representation is Some(original) {
    let usage = original.receipt.usage
    return (
      if usage.nodes > budget.limits.max_nodes ||
        usage.text_bytes > budget.limits.max_text_bytes {
        Err(CaptureLimit)
      } else {
        Ok(
          Some({
            input,
            usage: { ..usage, work: 0, },
            wire_nodes: original.receipt.nodes.to_int64(),
          }),
        )
      },
      0,
    )
  }
  guard input.rows is Some(view) else { return (Err(NotRelationOutput), 0) }
  let columns = IndexedRows::column_count(view)
  let rows = IndexedRows::row_count(view)
  let mut used = 0
  while used < quantum && cursor.row < rows {
    used += 1
    if cursor.column < 0 {
      if !charge_node(budget, 1) {
        return (Err(CaptureLimit), used)
      }
      cursor.column = 0
      cursor.name_position = Some(0)
    } else if cursor.column == columns {
      cursor.row += 1
      cursor.column = -1
    } else if cursor.name_position is Some(position) {
      let name = view.names[cursor.column]
      guard charge_stepped_measure_text(name, position, budget) is Some(next) else {
        return (Err(CaptureLimit), used)
      }
      cursor.name_position = if next == name.length() {
        None
      } else {
        Some(next)
      }
    } else {
      if cursor.cell is None {
        match serialization_export_cell(view, cursor.row, cursor.column) {
          Ok(Some(cell)) =>
            cursor.cell = start_stepped_measure_result(cell, cursor.workspace)
          Ok(None) => {
            if !charge_node(budget, 2) {
              return (Err(CaptureLimit), used)
            }
            cursor.column += 1
            cursor.name_position = Some(0)
            continue
          }
          Err(_) => return (Err(NotRelationOutput), used)
        }
      }
      guard cursor.cell is Some(cell) else { return (Err(CaptureLimit), used) }
      match advance_stepped_measure_result(cell, budget) {
        SteppedMeasureContinue => ()
        SteppedMeasureComplete => {
          cursor.cell = None
          cursor.column += 1
          cursor.name_position = Some(0)
        }
        SteppedMeasureLimit | SteppedMeasureWorkspaceLimit =>
          return (Err(CaptureLimit), used)
      }
    }
  }
  if !input.available() {
    return (Err(ClosedCapture), used)
  }
  (
    if cursor.row == rows {
      Ok(
        Some({
          input,
          usage: {
            nodes: budget.nodes,
            text_bytes: budget.text,
            work: budget.work,
          },
          wire_nodes: budget.nodes.to_int64() + budget.reference_wire_nodes,
        }),
      )
    } else {
      Ok(None)
    },
    used,
  )
}

///|
/// Prepare the checked pure segment after this authentic Content completion.
/// The source stays with its existing generation/Store owner. No encoder is
/// invoked and no Model call is authorized by constructing this view.
pub fn prepare_serialization_infer_input_segment(
  input : CompletedOutput,
  infer_step : Int32,
  limits : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
) -> GeneratedSequence? {
  guard completed_output_available(input) &&
    input.target is @pipeline.Step(step) &&
    input.completion.serialization_output == Some(step) else {
    return None
  }
  let sequence = match
    @lower.prepare_serialization_infer_input_sequence(
      @lower.sequence_owner(input.completion.sequence),
      step,
      infer_step,
      limits,
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  prepare_serialization_consumer_segment_sequence(
    input,
    sequence,
    step,
    infer_step - 1,
    max_work,
    max_entries,
  )
}

///|
/// Bind ordinary Relation consumers to the same live completed generation.
/// No metadata-only or restored encoder completion may substitute for this
/// borrowed output. Physical holding and cleanup stay with its existing owner.
pub fn prepare_serialization_consumer_segment(
  input : CompletedOutput,
  terminal : Int32,
  limits : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
) -> GeneratedSequence? {
  guard completed_output_available(input) &&
    input.target is @pipeline.Step(step) &&
    input.completion.serialization_output == Some(step) else {
    return None
  }
  let sequence = match
    @lower.prepare_serialization_consumer_sequence(
      @lower.sequence_owner(input.completion.sequence),
      step,
      terminal,
      limits,
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  prepare_serialization_consumer_segment_sequence(
    input, sequence, step, terminal, max_work, max_entries,
  )
}

///|
fn prepare_serialization_consumer_segment_sequence(
  input : CompletedOutput,
  sequence : @lower.PreparedSequence,
  step : Int32,
  terminal_step : Int32,
  max_work : Int32,
  max_entries : Int32,
) -> GeneratedSequence? {
  guard @lower.node_at(
      @lower.bound_preparation(@lower.sequence_owner(sequence)),
      terminal_step,
    )
    is Some(terminal) else {
    return None
  }
  let generated = match
    prepare_generated_sequence(
      input.completion.contracts,
      sequence,
      [],
      [@lower.node_id(terminal)],
      max_work,
      max_entries,
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  select_generated_sequence_range(generated, step + 1, terminal_step)
}
