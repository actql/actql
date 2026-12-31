///|
/// Metadata for an authenticated retained Content output. This grants neither
/// generation success nor receiving custody: only retained readmission may
/// use it with the original descriptor and verified immutable Store proof.
pub fn prepare_retained_serialization_completion(
  generated : GeneratedSequence,
  barrier : @lower.PreparedSerialization,
) -> CompletionPreparation? {
  let owner = @lower.serialization_owner(barrier)
  let step = @lower.serialization_step(barrier)
  guard physical_equal(generated_sequence_owner(generated), owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.serialization_matches_node(barrier, node) else {
    return None
  }
  Some({
    contracts: generated.contracts,
    sequence: generated.sequence,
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
  guard completed_output_available(input) &&
    !original.readmitted &&
    physical_equal(@lower.sequence_owner(original.sequence), owner) &&
    exact_input &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.serialization_matches_node(barrier, node) else {
    return None
  }
  Some({
    contracts: original.contracts,
    sequence: original.sequence,
    retained_ids: [@lower.node_id(node)],
    input_origins: operation_completion_input_origins(owner, step),
    selected_step: Some(step),
    selected_terminal_step: Some(step),
    serialization_output: Some(step),
  })
}

///|
/// Borrow only the authentic checked PRESERVE ORDER input occurrence. A chain
/// child retains the full semantic sequence, not a newly compiled prefix, so
/// its sequence length is not evidence of which output actually completed.
/// The exact owner/target, receiving edge and live completion are authoritative.
pub fn serialization_completed_producer_input(
  barrier : @lower.PreparedSerialization,
  read : ProducerRead,
) -> CompletedOutput? {
  let owner = @lower.serialization_owner(barrier)
  guard !@lower.serialization_requires_sort(barrier) &&
    producer_read_matches_operation_input(
      read,
      owner,
      @lower.serialization_step(barrier),
      0,
    ) &&
    prepare_serialization_completion(read.bound.output, barrier) is Some(_) else {
    return None
  }
  Some(read.bound.output)
}

///|
struct CompletedSerializationMeasure {
  source : CompletedOutput
  budget : ValueBudget
  workspace : RowWorkspace
  mut row : Int32
  mut column : Int32
  mut name_position : Int32?
  mut cell : SteppedValueMeasure?
}

///|
/// Use the existing row-admission meter and the original completed Relation.
/// No receiving reader or value copy is created for capacity observation.
pub fn start_completed_serialization_measure(
  output : CompletedOutput,
  limits : ValueLimits,
) -> Result[CompletedSerializationMeasure, CaptureIssue] {
  if !completed_output_available(output) {
    return Err(ClosedCapture)
  }
  guard output.table is Some(_) || output.representation is Some(_) else {
    return Err(NotRelationOutput)
  }
  let depth = limits.max_depth
  if depth < 0 || depth > (2147483647 - 4) / 2 {
    return Err(InvalidCaptureLimits)
  }
  value_budget(limits).map(budget => {
    source: output,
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
  source : CompletedOutput
  usage : ValueUsage
  wire_nodes : Int64
}

///|
pub fn completed_serialization_geometry_usage(
  geometry : CompletedSerializationGeometry,
  original : CompletedOutput,
) -> (ValueUsage, Int64)? {
  if !physical_equal(geometry.source, original) ||
    !completed_output_available(original) {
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
  let source = cursor.source
  let budget = cursor.budget
  if quantum <= 0 {
    return (Err(InvalidCaptureLimits), 0)
  }
  if !completed_output_available(source) {
    return (Err(ClosedCapture), 0)
  }
  if source.representation is Some(original) {
    let usage = original.receipt.usage
    return (
      if usage.nodes > budget.limits.max_nodes ||
        usage.text_bytes > budget.limits.max_text_bytes {
        Err(CaptureLimit)
      } else {
        Ok(
          Some({
            source,
            usage: { ..usage, work: 0, },
            wire_nodes: original.receipt.nodes.to_int64(),
          }),
        )
      },
      0,
    )
  }
  let table = source.table.unwrap()
  let names = RelationRows::field_names(table)
  let rows = IndexedRows::row_count(table)
  let mut used = 0
  while used < quantum && cursor.row < rows {
    used += 1
    if cursor.column < 0 {
      if !charge_node(budget, 1) {
        return (Err(CaptureLimit), used)
      }
      cursor.column = 0
      cursor.name_position = Some(0)
    } else if cursor.column == names.length() {
      cursor.row += 1
      cursor.column = -1
    } else if cursor.name_position is Some(position) {
      let name = names[cursor.column]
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
        let row = IndexedRow::{ table, row: cursor.row, }
        if !RowValues::value_present(row, cursor.column) {
          if !charge_node(budget, 2) {
            return (Err(CaptureLimit), used)
          }
          cursor.column += 1
          cursor.name_position = Some(0)
          continue
        }
        cursor.cell = start_stepped_measure_result(
          RowValues::value_at(row, cursor.column),
          cursor.workspace,
        )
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
  if !completed_output_available(source) {
    return (Err(ClosedCapture), used)
  }
  (
    if cursor.row == rows {
      Ok(
        Some({
          source,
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
