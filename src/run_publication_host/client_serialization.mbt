///|
pub(all) enum ClientSerializationPreparationIssue {
  MissingTask
  OutsideTask
  Barrier(@lower.SerializationPreparationIssue)
}

///|
/// Enumerate checked task occurrences, not authored syntax indices. Repeated
/// task occurrences retain their own coordinates and later borrowing duties.
pub fn prepared_client_serialization_occurrences(
  owner : PreparedClientProgram,
) -> Array[(Int32, Int32)] {
  client_graph_serialization_occurrences(owner.graph)
}

///|
/// Select the original terminal Content component before routing its Sources.
/// The component issuer still verifies the checked coordinates and Result roots.
pub fn prepared_client_terminal_serialization_occurrence(
  owner : PreparedClientProgram,
) -> (Int32, Int32)? {
  guard !@strategy.graph_program_has_effects(owner.graph) &&
    prepared_client_composed_infer_occurrences(owner) is Some(infers) &&
    infers.is_empty() else {
    return None
  }
  let occurrences = prepared_client_serialization_occurrences(owner)
  if occurrences.length() == 1 {
    occurrences.get(0)
  } else {
    None
  }
}

///|
/// Enumerate the original checked Effect graph without exposing an Effect-free
/// owner or manufacturing another preparation for physical task selection.
pub fn prepared_client_effect_serialization_occurrences(
  owner : PreparedClientEffectComputation,
) -> Array[(Int32, Int32)] {
  client_graph_serialization_occurrences(
    @strategy.checked_effect_computation_graph(owner.graph),
  )
}

///|
fn client_graph_serialization_occurrences(
  graph : @strategy.CheckedDAG,
) -> Array[(Int32, Int32)] {
  client_graph_serialization_occurrences_into(graph, () => [], (rows, row) => {
    rows.push(row)
  })
}

///|
fn[T] client_graph_serialization_occurrences_into(
  graph : @strategy.CheckedDAG,
  make : () -> T,
  append : (T, (Int32, Int32)) -> Unit,
) -> T {
  let occurrences = make()
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_owner(graph, task) is Some(preparation) &&
      @strategy.graph_task_interval(graph, task) is Some(interval) else {
      continue
    }
    let pipeline = @lower.pipeline(@lower.bound_preparation(preparation))
    for step in interval.first..<interval.end {
      if @pipeline.serialization_order(pipeline, step) is Some(_) {
        append(occurrences, (task, step))
      }
    }
  }
  occurrences
}

///|
pub(all) enum ClientSerializationPrefixIssue {
  Preparation(ClientSerializationPreparationIssue)
  ExternalInput
  Fragment(ClientTaskFragmentIssue)
}

///|
pub using @execution {type ClientSerializationInputIssue}

///|
/// An exact borrowed completion paired with its existing byte cursor. This is
/// not another execution/cleanup owner: the original driver retains the input
/// and the Store reservation. Row progress remains in ContentByteEncoder.
struct ClientSerializationInput {
  barrier : @lower.PreparedSerialization
  input : @execution.CompletedOutput
  encoder : @publication.ContentByteEncoder
  rows : Int32
  producer : (@execution.CompletedOutput, @execution.CompletedOutputOccurrence)?
  read : @execution.SerializationInputRead
  mut identity_original : @execution.CompletedRelationIdentityOriginal?
}

///|
pub fn bind_client_serialization_completed_input(
  barrier : @lower.PreparedSerialization,
  input : @execution.CompletedOutput,
  encoder : @publication.ContentByteEncoder,
  producer~ : @execution.ProducerRead? = None,
) -> Result[ClientSerializationInput, ClientSerializationInputIssue] {
  match validate_client_serialization_completed_input(barrier, input, encoder) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @execution.prepare_serialization_input_read(barrier, input)
    is Some(input_read) else {
    return Err(ForeignInput)
  }
  bind_client_serialization_input_read(barrier, input_read, encoder, producer)
}

///|
/// Use a checked completed input or the same ProducerRead held by the
/// serialization provider. The encoder borrows its rows until generation.
pub fn bind_client_serialization_input_read(
  barrier : @lower.PreparedSerialization,
  input_read : @execution.SerializationInputRead,
  encoder : @publication.ContentByteEncoder,
  producer : @execution.ProducerRead?,
) -> Result[ClientSerializationInput, ClientSerializationInputIssue] {
  let input = input_read.output()
  guard input_read.matches(barrier) else { return Err(ForeignInput) }
  let rows = match
    validate_client_serialization_layout(barrier, input, encoder) {
    Ok(rows) => rows
    Err(issue) => return Err(issue)
  }
  if producer is Some(read) {
    let matches = if @lower.serialization_requires_sort(barrier) {
      @execution.completed_output_matches_task_inputs(
        input,
        @lower.serialization_owner(barrier),
        [@execution.OperationOperand(@lower.serialization_step(barrier), 0)][:],
        [@execution.fixed_completed_relation_read(read)],
      )
    } else {
      match input_read.producer() {
        None =>
          @execution.producer_read_matches_operation_input(
            read,
            @lower.serialization_owner(barrier),
            @lower.serialization_step(barrier),
            0,
          ) &&
          @execution.producer_read_original_output(read)
          .map(original => {
            @execution.completed_output_same_occurrence(original, input)
          })
          .unwrap_or(false)
        Some(original) => physical_equal(original, read)
      }
    }
    if !matches {
      return Err(ForeignInput)
    }
  }
  match
    @publication.bind_content_byte_input(encoder, rows, () => {
      @execution.completed_output_available(input)
    }) {
    Ok(_) => ()
    Err(issue) => return Err(Encoding(issue))
  }
  // The encoder observes availability while binding. Fence a producer revoked
  // during that callback before the first byte can be generated.
  let producer = match input_read.producer() {
    Some(read) => Some(read)
    None => producer
  }
  let producer = match producer {
    None => None
    Some(read) => {
      guard @execution.producer_read_original_output(read) is Some(output) else {
        @publication.cancel_content_byte_encoder(encoder)
        return Err(InputUnavailable)
      }
      Some((output, @execution.producer_read_source_occurrence(read)))
    }
  }
  Ok({
    barrier,
    input,
    encoder,
    rows,
    producer,
    read: input_read,
    identity_original: None,
  })
}

///|
pub fn client_serialization_input_rows(
  value : ClientSerializationInput,
) -> Int32 {
  value.rows
}

///|
/// Only the next original row may enter this cursor. Busy, failed or repeated
/// calls cannot advance that ordinal or duplicate/omit rows in the completion.
pub fn start_client_serialization_input_row(
  value : ClientSerializationInput,
  row : Int32,
) -> Result[Unit, ClientSerializationInputIssue] {
  if row != @publication.content_byte_completed_rows(value.encoder) {
    return Err(InvalidRow)
  }
  start_client_serialization_row(
    value.barrier,
    value.input,
    value.read.producer(),
    value.rows,
    row,
    value.encoder,
  )
}

///|
/// Resolve finite Host ceilings against the author guards using the checked
/// profile. This is not resource reservation or an input/order completion.
pub fn start_client_serialization_encoder(
  barrier : @lower.PreparedSerialization,
  max_rows~ : Int32,
  max_bytes~ : Int32,
  max_value_nodes~ : Int32,
  max_value_depth~ : Int32,
  max_frames~ : Int32,
) -> Result[
  @publication.ContentByteEncoder,
  @publication.ContentSerializationIssue,
] {
  if max_rows < 0 || max_bytes < 0 {
    return Err(ContentInvalidLimits)
  }
  let (row_guard, byte_guard) = @lower.serialization_author_guards(barrier)
  let rows = match row_guard {
    Some(value) if value < max_rows.to_int64() => value.to_int()
    _ => max_rows
  }
  let bytes = match byte_guard {
    Some(value) if value < max_bytes.to_int64() => value.to_int()
    _ => max_bytes
  }
  @publication.start_content_byte_encoder(
    @pipeline.serialization_profile(@lower.serialization_checked(barrier)),
    max_rows=rows,
    max_bytes=bytes,
    max_value_nodes~,
    max_value_depth~,
    max_frames~,
  )
}

///|
/// Select an exact checked barrier inside this task's owned range. This is
/// preparation, not execution: retaining input, physical budget, Store custody
/// and ReferenceIssuer evidence must be admitted before byte generation.
pub fn prepare_client_serialization(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_work~ : Int32,
) -> Result[@lower.PreparedSerialization, ClientSerializationPreparationIssue] {
  prepare_client_graph_serialization(owner.graph, task, step, max_work~)
}

///|
/// Borrow the same checked Effect task. This does not create a pure Program,
/// another admission or permission to generate/write bytes.
pub fn prepare_client_effect_serialization(
  owner : PreparedClientEffectComputation,
  task : Int32,
  step : Int32,
  max_work~ : Int32,
) -> Result[@lower.PreparedSerialization, ClientSerializationPreparationIssue] {
  prepare_client_graph_serialization(
    @strategy.checked_effect_computation_graph(owner.graph),
    task,
    step,
    max_work~,
  )
}

///|
fn prepare_client_graph_serialization(
  graph : @strategy.CheckedDAG,
  task : Int32,
  step : Int32,
  max_work~ : Int32,
) -> Result[@lower.PreparedSerialization, ClientSerializationPreparationIssue] {
  guard @strategy.graph_task_owner(graph, task) is Some(preparation) else {
    return Err(MissingTask)
  }
  guard @strategy.graph_task_interval(graph, task) is Some(interval) &&
    step >= interval.first &&
    step < interval.end else {
    return Err(OutsideTask)
  }
  @lower.prepare_serialization(preparation, step, max_work~).map_err(issue => {
    Barrier(issue)
  })
}

///|
/// Lower the actual checked input, not the adjacent authored step. An external
/// input needs its existing capture/producer binding; it is not recomputed here.
/// This fragment is computation evidence, not permission to issue a ContentRef.
pub fn issue_prepared_client_serialization_prefix_fragment(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskFragmentNode, ClientSerializationPrefixIssue] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(Fragment(InvalidLimits))
  }
  let barrier = match
    prepare_client_serialization(
      owner,
      task,
      step,
      max_work=max_preparation_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(issue))
  }
  let terminal = match
    @pipeline.serialization_order_input(@lower.serialization_order(barrier)) {
    Step(index) => index
    Input(_) => return Err(ExternalInput)
  }
  guard @strategy.graph_task_interval(owner.graph, task) is Some(interval) else {
    return Err(Fragment(MissingTask))
  }
  let selected = if client_task_receives_serialization_input(
      owner.graph,
      task,
      step,
    ) {
    Some(step)
  } else {
    None
  }
  if terminal < interval.first && selected is None {
    return Err(ExternalInput)
  }
  if @pipeline.serialization_sort(@lower.serialization_checked(barrier))
    is Some(_) {
    guard @lower.node_at(
        @lower.bound_preparation(@lower.serialization_owner(barrier)),
        step,
      )
      is Some(output) else {
      return Err(Fragment(MissingOutput))
    }
    // Preserve the real checked Source/producer ports using the same task
    // emitter as acquired Compute. Only the internal sort is included here;
    // no acquisition, byte generation or capture inventory is fabricated.
    let construction = match
      construct_client_task_pipeline_prefix(
        @lower.serialization_owner(barrier),
        step,
        @lower.node_id(output),
        selected,
        Some(step),
        true,
        sequence_limits,
        max_wire_bytes,
        max_nodes,
        max_depth,
        serialization_input=Some(
          (
            barrier,
            client_serialization_relation_producer(owner.graph, task, barrier).map(producer => {
                producer.1
              },
            ),
          ),
        ),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Fragment(Pipeline(issue)))
    }
    return issue_client_task_fragment_body(
      @lower.serialization_owner(barrier),
      @pipeline.Step(step),
      "task_" + task.to_string() + "_before_serialize_" + step.to_string(),
      construction,
      max_wire_bytes,
      max_nodes,
      max_depth,
      serialization_input=Some(barrier),
    ).map_err(issue => Fragment(issue))
  }
  issue_client_compute_prefix_fragment_for_owner(
    @lower.serialization_owner(barrier),
    step - 1,
    terminal,
    "task_" + task.to_string() + "_before_serialize_" + step.to_string(),
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map_err(issue => Fragment(issue))
}

///|
/// Read only the live completion of this exact input port. Dense and sparse
/// representations use their existing typed accessors; inability to read a
/// coordinate is never converted to absence or NULL. Sorting/order fulfillment,
/// reservation, Store custody and publication are still barrier obligations.
pub fn start_client_serialization_completed_row(
  barrier : @lower.PreparedSerialization,
  input : @execution.CompletedOutput,
  row : Int32,
  encoder : @publication.ContentByteEncoder,
) -> Result[Unit, ClientSerializationInputIssue] {
  let rows = match
    validate_client_serialization_completed_input(barrier, input, encoder) {
    Ok(rows) => rows
    Err(issue) => return Err(issue)
  }
  start_client_serialization_row(barrier, input, None, rows, row, encoder)
}

///|
fn start_client_serialization_row(
  barrier : @lower.PreparedSerialization,
  input : @execution.CompletedOutput,
  producer : @execution.ProducerRead?,
  rows : Int32,
  row : Int32,
  encoder : @publication.ContentByteEncoder,
) -> Result[Unit, ClientSerializationInputIssue] {
  if row < 0 || row >= rows {
    return Err(InvalidRow)
  }
  let checked = @lower.serialization_checked(barrier)
  let schema = @pipeline.serialization_input_schema(checked)
  @publication.start_content_runtime_row(
    encoder,
    column => {
      if !@execution.completed_output_available(input) {
        return @publication.ContentInputUnavailable
      }
      guard @schema.field_at(schema, column) is Some(field) else {
        return @publication.ContentInputUnavailable
      }
      if field.presence == @schema.Required {
        let cell = match producer {
          None => @execution.completed_cell(input, row, column)
          Some(read) => @execution.producer_read_cell(read, row, column)
        }
        match cell {
          Some(Null) => @publication.ContentPresent(@values.null_value())
          Some(Number(number)) =>
            match @values.number_value(number) {
              Some(value) => @publication.ContentPresent(value)
              None => @publication.ContentInputUnavailable
            }
          Some(Boolean(boolean)) =>
            @publication.ContentPresent(@values.boolean_value(boolean))
          Some(Text(text)) => @publication.ContentText(text)
          Some(Captured(value)) => @publication.ContentPresent(value)
          None => @publication.ContentInputUnavailable
        }
      } else {
        let cell = match producer {
          None => @execution.completed_presence_cell(input, row, column)
          Some(read) =>
            @execution.producer_read_presence_cell(read, row, column)
        }
        match cell {
          Ok(Absent) => @publication.ContentAbsent
          Ok(Present(value)) => @publication.ContentPresent(value)
          Err(_) => @publication.ContentInputUnavailable
        }
      }
    },
    () => @execution.completed_output_available(input),
  ).map_err(issue => Encoding(issue))
}

///|
fn validate_client_serialization_completed_input(
  barrier : @lower.PreparedSerialization,
  input : @execution.CompletedOutput,
  encoder : @publication.ContentByteEncoder,
) -> Result[Int32, ClientSerializationInputIssue] {
  let owner = @lower.serialization_owner(barrier)
  let target = @pipeline.serialization_order_input(
    @lower.serialization_order(barrier),
  )
  if !@execution.completed_output_available(input) {
    return Err(InputUnavailable)
  }
  if @pipeline.serialization_sort(@lower.serialization_checked(barrier))
    is Some(_) {
    if !@execution.completed_output_matches_serialization_sort(input, barrier) {
      return Err(InputOrderUnfulfilled)
    }
  } else if !@execution.completed_output_matches_port(input, owner, target) {
    return Err(ForeignInput)
  }
  validate_client_serialization_layout(barrier, input, encoder)
}

///|
fn validate_client_serialization_layout(
  barrier : @lower.PreparedSerialization,
  input : @execution.CompletedOutput,
  encoder : @publication.ContentByteEncoder,
) -> Result[Int32, ClientSerializationInputIssue] {
  if !@execution.completed_output_available(input) {
    return Err(InputUnavailable)
  }
  if !@execution.completed_has_cell_access(input) {
    return Err(RepresentationUnavailable)
  }
  let rows = @execution.completed_row_count(input)
  let (row_guard, _) = @lower.serialization_author_guards(barrier)
  if row_guard is Some(guard_value) && rows.to_int64() > guard_value {
    return Err(RowLimit)
  }
  let checked = @lower.serialization_checked(barrier)
  if !@publication.content_byte_profile_matches(
      encoder,
      @pipeline.serialization_profile(checked),
    ) {
    return Err(ProfileMismatch)
  }
  Ok(rows)
}
