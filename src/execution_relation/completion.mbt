///|
/// Created after local execution succeeds, or after an installed trusted Host
/// verifier accepts an external realization of the retained final target.
/// This is component evidence, not whole-Program admission/publication evidence.
struct CompletedSequence {
  // Fresh only at successful completion, preserved by verified representation
  // conversion. Equal owner/target/CID does not identify the same completion.
  result_identity : Ref[Unit]
  // A readmitted fact may supply a producer, not complete a pending task.
  readmitted : Bool
  serialization_output : Int32?
  contracts : RegisteredRelationContracts
  sequence : @lower.PreparedSequence
  store : CompletedStore
  // Strong ownership anchors: keep upstream completions alive with this result.
  // This retention is intentional even when no subsequent cell read needs them.
  _producer_inputs : Array[BoundProducerInput]
  input_bindings : Array[ProducerBindingIdentity]
  live : (() -> Bool)?
}

///|
/// The parent preserves the exact checked owner and Parameter bindings; a raw
/// TableStore or caller-supplied rows cannot construct a successful output.
struct CompletedOutput {
  completion : CompletedSequence
  target : @pipeline.Target
  table : CompletedTable?
  representation : RetainedOutputMaterial?
}

///|
/// Restrict an existing completion without copying/re-admitting its storage or
/// weakening its original liveness. This cannot manufacture successful output.
pub fn restrict_completed_output(
  output : CompletedOutput,
  live : () -> Bool,
) -> CompletedOutput {
  let original = output.completion
  // Capture only the logical predicate, not the original completion's storage.
  // A verified representation conversion must not retain old row buffers just
  // because this result had an additional logical-use restriction.
  let original_live = original.live
  let completion = {
    ..original,
    live: Some(fn() {
      let prior = match original_live {
        None => true
        Some(check) => check()
      }
      prior && live()
    }),
  }
  { ..output, completion, }
}

///|
/// Anchor a bounded provider's terminal output to the task-level fixed inputs
/// the provider was started with. A multi-step provider seals its terminal
/// step over internal operation inputs; the task boundary needs the receiving
/// ports instead. The caller must pass exactly the reads it gave the provider.
/// Storage, liveness and result identity are unchanged; upstream completions
/// stay anchored alongside the provider's own anchors.
pub fn anchor_completed_output_inputs(
  output : CompletedOutput,
  inputs : Array[ProducerRead],
) -> CompletedOutput? {
  let original = output.completion
  let owner = @lower.sequence_owner(original.sequence)
  if original.readmitted ||
    !completed_output_available(output) ||
    inputs.length() !=
    @lower.preparation_input_count(@lower.bound_preparation(owner)) {
    return None
  }
  for index, input in inputs {
    if !physical_equal(input.bound.receiver, owner) ||
      input.bound.input_index != index ||
      !producer_read_available(input) {
      return None
    }
  }
  let anchors = original._producer_inputs.copy()
  for input in inputs {
    anchors.push(input.bound)
  }
  let completion = {
    ..original,
    _producer_inputs: anchors,
    input_bindings: inputs.map(input => input.bound.identity),
  }
  Some({ ..output, completion, })
}

///|
/// Seal a trusted bounded chain over the exact supplied reads it consumed.
/// The caller must pass the same reads supplied at start, not equal row data.
/// Their immutable identities retain the scan without borrowing its authority.
pub fn anchor_completed_output_supplied_inputs(
  output : CompletedOutput,
  inputs : Array[SuppliedRelationRead],
) -> CompletedOutput? {
  let original = output.completion
  let owner = @lower.sequence_owner(original.sequence)
  if original.readmitted ||
    !completed_output_available(output) ||
    inputs.length() !=
    @lower.preparation_input_count(@lower.bound_preparation(owner)) {
    return None
  }
  for index, input in inputs {
    if !supplied_relation_read_matches_input(input, owner, index) {
      return None
    }
  }
  Some({
    ..output,
    completion: {
      ..original,
      input_bindings: inputs.map(input => input.identity),
    },
  })
}

///|
/// Exact supplied-input provenance of an independently valid completion.
/// Rebinding the same scan creates a different read occurrence and is rejected.
/// Input liveness was checked at execution/anchoring, not again after completion.
pub fn completed_output_matches_supplied_inputs(
  output : CompletedOutput,
  inputs : Array[SuppliedRelationRead],
) -> Bool {
  let completion = output.completion
  let owner = @lower.sequence_owner(completion.sequence)
  let count = @lower.preparation_input_count(@lower.bound_preparation(owner))
  if completion.readmitted ||
    !completed_output_available(output) ||
    inputs.length() != count ||
    completion.input_bindings.length() != count {
    return false
  }
  for index, input in inputs {
    if !physical_equal(input.receiver, owner) ||
      input.input_index != index ||
      !physical_equal(completion.input_bindings[index], input.identity) {
      return false
    }
  }
  true
}

///|
/// Verify the exact immutable scans underlying sealed supplied input bindings.
/// Acquisition owners use this without reconstructing read occurrences or
/// treating equal row content as input identity.
pub fn completed_output_matches_captured_inputs(
  output : CompletedOutput,
  inputs : Array[CapturedRows],
) -> Bool {
  let completion = output.completion
  let owner = @lower.sequence_owner(completion.sequence)
  let count = @lower.preparation_input_count(@lower.bound_preparation(owner))
  if completion.readmitted ||
    !completed_output_available(output) ||
    inputs.length() != count ||
    completion.input_bindings.length() != count {
    return false
  }
  for index, input in inputs {
    let identity = completion.input_bindings[index]
    guard identity.carrier is None &&
      identity.input_index == index &&
      identity.supplied is Some(actual) &&
      physical_equal(actual, input) &&
      physical_equal(captured_owner(input), owner) &&
      captured_origin(input) == SuppliedInput(index) else {
      return false
    }
  }
  true
}

///|
/// Anchor the exact ordered inputs of a selected operation. A physical task
/// may have fewer receiving ports than its enclosing authored Stage.
pub fn anchor_completed_output_operation_inputs(
  output : CompletedOutput,
  step : Int32,
  inputs : Array[ProducerRead],
) -> CompletedOutput? {
  let original = output.completion
  let owner = @lower.sequence_owner(original.sequence)
  guard !original.readmitted &&
    completed_output_available(output) &&
    output.target == @pipeline.Step(step) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.node_input_count(node) == inputs.length() else {
    return None
  }
  for index, input in inputs {
    if !producer_read_matches_operation_input(input, owner, step, index) {
      return None
    }
  }
  let anchors = original._producer_inputs.copy()
  for input in inputs {
    anchors.push(input.bound)
  }
  let completion = {
    ..original,
    _producer_inputs: anchors,
    input_bindings: inputs.map(input => input.bound.identity),
  }
  Some({ ..output, completion, })
}

///|
/// Seal a fixed task over its exact ordered mixture of completed and supplied
/// Relation reads. The selected operation coordinate is distinct from the
/// enclosing Stage input position; neither can be inferred from equal rows.
pub fn anchor_completed_output_fixed_inputs(
  output : CompletedOutput,
  selected_step : Int32?,
  inputs : Array[FixedRelationRead],
) -> CompletedOutput? {
  let original = output.completion
  let owner = @lower.sequence_owner(original.sequence)
  let prepared = @lower.bound_preparation(owner)
  let expected = match selected_step {
    Some(step) => {
      guard output.target == @pipeline.Step(step) &&
        @lower.node_at(prepared, step) is Some(node) else {
        return None
      }
      @lower.node_input_count(node)
    }
    None => @lower.preparation_input_count(prepared)
  }
  if original.readmitted ||
    !completed_output_available(output) ||
    inputs.length() != expected {
    return None
  }
  let anchors = original._producer_inputs.copy()
  let bindings = []
  for index, input in inputs {
    let matches = match selected_step {
      Some(step) =>
        fixed_relation_read_matches_operation_input(input, owner, step, index)
      None => fixed_relation_read_matches_input(input, owner, index)
    }
    if !matches {
      return None
    }
    match input {
      CompletedRelation(read) => {
        anchors.push(read.bound)
        bindings.push(read.bound.identity)
      }
      SuppliedRelation(read) => bindings.push(read.identity)
    }
  }
  Some({
    ..output,
    completion: {
      ..original,
      _producer_inputs: anchors,
      input_bindings: bindings,
    },
  })
}

///|
/// Completed output provenance does not require an upstream to remain live.
/// It does require the exact selected input occurrence and receiving port.
pub fn completed_output_matches_fixed_inputs(
  output : CompletedOutput,
  selected_step : Int32?,
  inputs : Array[FixedRelationRead],
) -> Bool {
  let completion = output.completion
  let owner = @lower.sequence_owner(completion.sequence)
  let prepared = @lower.bound_preparation(owner)
  let expected = match selected_step {
    Some(step) => {
      guard output.target == @pipeline.Step(step) &&
        @lower.node_at(prepared, step) is Some(node) else {
        return false
      }
      @lower.node_input_count(node)
    }
    None => @lower.preparation_input_count(prepared)
  }
  if completion.readmitted ||
    !completed_output_available(output) ||
    inputs.length() != expected ||
    completion.input_bindings.length() != expected {
    return false
  }
  for index, input in inputs {
    let identity = completion.input_bindings[index]
    match input {
      CompletedRelation(read) => {
        if !physical_equal(read.bound.receiver, owner) ||
          !physical_equal(identity, read.bound.identity) {
          return false
        }
        match selected_step {
          Some(step) =>
            if !producer_read_binding_matches_operation_input(
                read, owner, step, index,
              ) {
              return false
            }
          None => if read.bound.input_index != index { return false }
        }
      }
      SuppliedRelation(read) => {
        if !physical_equal(read.receiver, owner) ||
          !physical_equal(identity, read.identity) {
          return false
        }
        let matches = match selected_step {
          Some(step) =>
            @lower.node_at(prepared, step).bind(node => {
              @lower.node_input_target(node, index)
            }) ==
            Some(@pipeline.Input(read.input_index))
          None => read.input_index == index
        }
        // A sealed result remains valid after the original supplied read is
        // retired. Check its exact position without re-reading its liveness.
        if !matches {
          return false
        }
      }
    }
  }
  true
}

///|
pub fn completed_output(
  completion : CompletedSequence,
  target : @pipeline.Target,
) -> CompletedOutput? {
  if !completion_is_live(completion) {
    return None
  }
  let store = completion.store
  if store is RetainedStore(_, retained_target, material) {
    return if target == retained_target && (material.available)() {
      Some({ completion, target, table: None, representation: Some(material), })
    } else {
      None
    }
  }
  // An acquisition completion retains one exact checked target outside its
  // adjacent pure fragment. Do not expose any other target through that store.
  if store is ImportedStore(_, retained_target, table) {
    return if target == retained_target {
      Some({ completion, target, table: Some(table), representation: None, })
    } else {
      None
    }
  }
  let slot = match target {
    Input(i) => {
      if i < 0 || i >= store.input_count() {
        return None
      }
      i
    }
    Step(i) => {
      if i < 0 || i >= @lower.sequence_count(completion.sequence) {
        return None
      }
      store.input_count() + i
    }
  }
  guard store.table_at(slot) is Some(table) else { return None }
  Some({ completion, target, table: Some(table), representation: None, })
}

///|
pub fn completed_row_count(output : CompletedOutput) -> Int32 {
  match output.table {
    Some(table) => IndexedRows::row_count(table)
    None => output.representation.unwrap().receipt.rows
  }
}

///|
/// Inspect an existing completion's exact bound owner and retained target.
/// This neither constructs evidence nor validates a connector's input/attempt
/// relationship; that remains the installed completion verifier's obligation.
pub fn completed_output_matches_port(
  output : CompletedOutput,
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
) -> Bool {
  if output.target is Step(index) &&
    output.completion.serialization_output != Some(index) &&
    @lower.sequence_serialization_input_kernel(
      output.completion.sequence,
      index,
    )
    is Some(_) {
    // The private sorted Relation is not the Content metadata output, even
    // though both belong to the same checked barrier coordinate.
    return false
  }
  physical_equal(@lower.sequence_owner(output.completion.sequence), owner) &&
  output.target == target &&
  completed_output_available(output)
}

///|
/// Physical completion of the exact compiler-prepared serialization sort.
/// Equal schemas/rows or a completion of the unsorted input are insufficient.
pub fn completed_output_matches_serialization_sort(
  output : CompletedOutput,
  barrier : @lower.PreparedSerialization,
) -> Bool {
  let step = @lower.serialization_step(barrier)
  !output.completion.readmitted &&
  output.completion.serialization_output is None &&
  completed_output_available(output) &&
  output.target == Step(step) &&
  physical_equal(
    @lower.sequence_owner(output.completion.sequence),
    @lower.serialization_owner(barrier),
  ) &&
  @lower.sequence_matches_serialization_sort(
    output.completion.sequence,
    barrier,
  )
}

///|
fn completed_output_relation_schema(output : CompletedOutput) -> @schema.Schema {
  if output.target is Step(index) &&
    output.completion.serialization_output != Some(index) &&
    @lower.sequence_serialization_input_kernel(
      output.completion.sequence,
      index,
    )
    is Some(kernel) {
    return @lower.kernel_output_schema(kernel)
  }
  @lower.preparation_schema_at(
    @lower.bound_preparation(@lower.sequence_owner(output.completion.sequence)),
    output.target,
  ).unwrap()
}

///|
/// Exact fixed-input provenance, in receiving-port order. This does not infer
/// input identity from equal rows, schemas or CIDs, and does not revalidate the
/// upstream's current liveness after this independent result has completed.
pub fn completed_output_matches_inputs(
  output : CompletedOutput,
  inputs : Array[ProducerRead],
) -> Bool {
  let completion = output.completion
  let owner = @lower.sequence_owner(completion.sequence)
  let count = @lower.preparation_input_count(@lower.bound_preparation(owner))
  if completion.readmitted ||
    inputs.length() != count ||
    completion.input_bindings.length() != count ||
    !completed_output_available(output) {
    return false
  }
  for index, input in inputs {
    if !physical_equal(input.bound.receiver, owner) ||
      input.bound.input_index != index {
      return false
    }
  }
  // Generated execution can receive the bindings in a different array order;
  // their checked port positions, not that incidental order, are authoritative.
  for identity in completion.input_bindings {
    guard identity.carrier is None &&
      identity.supplied is None &&
      inputs.get(identity.input_index) is Some(input) &&
      physical_equal(input.bound.identity, identity) else {
      return false
    }
  }
  true
}

///|
/// Verify the receiving-port proof of one selected checked operation.
pub fn completed_output_matches_operation_inputs(
  output : CompletedOutput,
  step : Int32,
  inputs : Array[ProducerRead],
) -> Bool {
  let completion = output.completion
  let owner = @lower.sequence_owner(completion.sequence)
  guard !completion.readmitted &&
    completed_output_available(output) &&
    output.target == @pipeline.Step(step) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.node_input_count(node) == inputs.length() &&
    completion.input_bindings.length() == inputs.length() else {
    return false
  }
  for index, input in inputs {
    if !producer_read_binding_matches_operation_input(input, owner, step, index) ||
      !physical_equal(completion.input_bindings[index], input.bound.identity) {
      return false
    }
  }
  true
}

///|
pub fn completed_column_count(output : CompletedOutput) -> Int32 {
  match output.table {
    Some(table) => IndexedRows::column_count(table)
    None => @schema.field_count(output.representation.unwrap().receipt.schema)
  }
}

///|
pub fn completed_column_name(
  output : CompletedOutput,
  column : Int32,
) -> String? {
  match output.table {
    Some(table) => RelationRows::field_names(table).get(column)
    None =>
      @schema.field_at(output.representation.unwrap().receipt.schema, column).map(field => {
          @schema.reference_name(field.name)
        },
      )
  }
}

///|
/// Scalars and admitted nested values are immutable. No row/container accessor
/// exposes the retained table or permits alteration of producer evidence.
pub fn completed_cell(
  output : CompletedOutput,
  row : Int32,
  column : Int32,
) -> Value? {
  guard output.table is Some(table) else { return None }
  // A recovered table's backing may remain after its receiving permit ends.
  // Its direct scalar view must observe the same revocation as ProducerRead.
  if output.completion.readmitted && !completed_output_available(output) {
    return None
  }
  completed_table_cell(table, row, column)
}

///|
fn completed_table_cell(
  table : CompletedTable,
  row : Int32,
  column : Int32,
) -> Value? {
  if table is PresenceTable(values) {
    guard values.rows.get(row) is Some(value) else { return None }
    return relation_row_required_value(value, column).to_option().map(capture)
  }
  if row < 0 ||
    row >= IndexedRows::row_count(table) ||
    column < 0 ||
    column >= IndexedRows::row_width(table, row) {
    return None
  }
  Some(IndexedRows::read_cell(table, row, column))
}

///|
/// A typed presence read is distinct from ordinary value access and unavailable
/// completion. It does not refine the checked schema for later expressions.
pub fn completed_presence_cell(
  output : CompletedOutput,
  row : Int32,
  column : Int32,
) -> Result[RelationCell, RelationPresenceIssue] {
  if !completed_output_available(output) {
    return Err(Unavailable)
  }
  completed_table_presence_cell(output.table, row, column)
}

///|
fn completed_table_presence_cell(
  backing : CompletedTable?,
  row : Int32,
  column : Int32,
) -> Result[RelationCell, RelationPresenceIssue] {
  guard backing is Some(PresenceTable(table)) &&
    table.rows.get(row) is Some(value) else {
    return Err(InvalidLayout)
  }
  relation_row_cell(value, column)
}

///|
/// Capability of this admitted representation, not a claim about the result's
/// validity. A cell-based consumer must admit conversion before starting work
/// when false; it must not interpret absent cell access as NULL or an empty row.
pub fn completed_has_cell_access(output : CompletedOutput) -> Bool {
  output.table is Some(_)
}

///|
/// Logical-use restrictions and this physical copy's availability are distinct.
/// Loss of a representation does not rewrite the immutable completion record.
pub fn completed_output_available(output : CompletedOutput) -> Bool {
  if !completion_is_live(output.completion) {
    return false
  }
  match output.representation {
    None => true
    Some(material) => (material.available)()
  }
}
