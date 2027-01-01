///|
fn prepare_captured_pending_data_edge_read(
  run : CapturedDAG,
  edge : DataEdge,
  source : @execution.CompletedOutput,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@execution.ProducerRead, RunIssue] {
  guard run.graph.owners_at(edge.consumer) is Some(receiver) &&
    run.graph.owners_at(edge.producer) is Some(producer) else {
    return Err(ForeignCandidate)
  }
  let binding = match (edge.operation_input, edge.source_input) {
    (Some((step, port)), None) =>
      @execution.bind_completed_operation_input(
        receiver, step, port, producer, source,
      )
    _ =>
      @execution.bind_completed_input(
        receiver,
        edge.source_input.unwrap_or(edge.input),
        producer,
        source,
      )
  }
  let binding = match binding {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  @execution.prepare_producer_read(
    receiver, binding, max_entries, max_name_bytes,
  ).map_err(issue => Read(issue))
}

///|
/// One finished export of a Result retained by its complete producer Unit.
/// Each consumer borrows the same admitted rows through its own checked edge.
struct CapturedCompletedUnitResultHandoff {
  unit : CapturedCompletedUnitResults
  index : Int32
  producer : Int32
  port : @ports.ResultPort
  receipt : @execution.CompletedRelationExportReceipt
  source : @execution.CompletedOutput
  retained : () -> Bool
}

///|
/// A checked Result export tied to the exact Unit pin that opened it.
pub struct CapturedCompletedUnitPinnedExport {
  priv unit : CapturedCompletedUnitResults
  priv index : Int32
  preparation : @execution.CompletedResultRelationExportPreparation
}

///|
pub fn start_captured_completed_unit_pinned_export(
  unit : CapturedCompletedUnitResults,
  index : Int32,
  view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[CapturedCompletedUnitPinnedExport, @execution.CompletedExportIssue] {
  guard captured_completed_unit_result_at(unit, index) is Some(borrow) else {
    return Err(ForeignMaterial)
  }
  start_captured_any_result_borrow_export(
    borrow, view, max_rows, values, payload_wire, logical_wire, schema, max_batch_bytes,
  ).map(preparation => { unit, index, preparation, })
}

///|
/// Physical backing of the exact export already opened on the Unit pin.
pub(all) enum CapturedCompletedUnitResultExportBacking[T] {
  PinnedUnitResultExport(CapturedCompletedUnitPinnedExport)
  ResidentUnitResultExport(
    @execution.ManagedCompletedOutput[T],
    @execution.ManagedPublicationBridge[T],
  )
}

///|
/// Bind the exact checked export on the Unit pin to its receiving ports.
/// Resident completions still need their original canonical bridge.
pub fn[T] prepare_captured_completed_unit_result_handoff(
  unit : CapturedCompletedUnitResults,
  index : Int32,
  backing : CapturedCompletedUnitResultExportBacking[T],
  preparation : @execution.CompletedResultRelationExportPreparation,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Result[CapturedCompletedUnitResultHandoff, RunIssue] {
  guard captured_completed_unit_result_at(unit, index) is Some(borrow) else {
    return Err(ForeignCandidate)
  }
  let occurrence = captured_any_result_borrow_occurrence(borrow)
  let port = @execution.managed_result_occurrence_port(occurrence)
  guard graph_stage_target_task(
      unit.run.graph,
      unit.unit,
      @ports.port_target(port),
    )
    is Some(producer) &&
    @execution.completed_relation_export_original_source(receipt)
    is Some(original) &&
    @execution.completed_has_cell_access(original) else {
    return Err(ForeignCandidate)
  }
  let retained_backing = match backing {
    PinnedUnitResultExport(pinned_export) => {
      guard physical_equal(pinned_export.unit, unit) &&
        pinned_export.index == index &&
        physical_equal(pinned_export.preparation, preparation) &&
        !captured_any_result_borrow_requires_managed_export(borrow) &&
        captured_any_result_borrow_export_original_output(borrow, receipt)
        is Some(pinned) &&
        @execution.completed_relation_export_has_output_identity(
          receipt, pinned,
        ) &&
        @execution.completed_result_export_preparation_matches_owner(
          preparation, occurrence, original,
        ) else {
        return Err(ForeignCandidate)
      }
      () => true
    }
    ResidentUnitResultExport(output, bridge) => {
      guard captured_any_result_borrow_matches_managed(borrow, output) &&
        @execution.managed_publication_bridge_matches_result_export(
          bridge, output, preparation, occurrence,
        ) else {
        return Err(ForeignCandidate)
      }
      () => @execution.managed_publication_bridge_retained(bridge)
    }
  }
  let retained = () => {
    captured_completed_unit_results_match(unit, unit.run, unit.unit) &&
    captured_any_result_borrow_retained(borrow) &&
    retained_backing() &&
    @execution.completed_relation_export_has_output_identity(receipt, original)
  }
  guard @execution.borrow_completed_result_export_input(
      preparation, receipt, original, retained,
    )
    is Some(source) else {
    return Err(ForeignCandidate)
  }
  Ok({ unit, index, producer, port, receipt, source, retained, })
}

///|
/// Borrow the exact confirmed Result export from this Unit member. A caller
/// cannot choose a different receipt with equal bytes or a different Result.
pub fn captured_completed_unit_result_export_original(
  value : CapturedCompletedUnitResultHandoff,
  unit : CapturedCompletedUnitResults,
  index : Int32,
) -> (@ports.ResultPort, @execution.CompletedRelationExportReceipt)? {
  if physical_equal(value.unit, unit) &&
    value.index == index &&
    (value.retained)() {
    Some((value.port, value.receipt))
  } else {
    None
  }
}

///|
/// Verify that the selected Unit Result was exported from the exact terminal
/// completion of its producer task. A checked Result view can project or
/// order rows, but its receipt must still hold the original completed output.
pub fn captured_completed_unit_result_export_matches_output(
  value : CapturedCompletedUnitResultHandoff,
  run : CapturedDAG,
  unit : Int32,
  task : Int32,
  output : @execution.CompletedOutput,
) -> Bool {
  value.producer == task &&
  captured_completed_unit_results_match(value.unit, run, unit) &&
  (value.retained)() &&
  @execution.completed_relation_export_matches_output(value.receipt, output) &&
  (value.retained)()
}

///|
/// The exact canonical representation staged at the receiving port. The
/// completed consumer still needs its own proof that it used this original.
pub fn captured_completed_unit_result_input_original(
  value : CapturedCompletedUnitResultHandoff,
) -> @execution.CompletedOutput? {
  if (value.retained)() {
    Some(value.source)
  } else {
    None
  }
}

///|
/// Check the very Reader staged at the checked receiving edge. A second
/// Reader of the same canonical output cannot replace it, and another
/// receiving port cannot borrow this edge's proof.
pub fn captured_completed_unit_result_input_matches(
  value : CapturedCompletedUnitResultHandoff,
  edge_index : Int32,
  read : @execution.ProducerRead,
) -> Bool {
  let run = value.unit.run
  @graph.graph_data_at(run.graph, edge_index) is Some(edge) &&
  !run.done[edge.consumer] &&
  captured_completed_unit_result_input_retained(value, edge_index, read) &&
  @execution.producer_read_original_output(read) is Some(original) &&
  physical_equal(original, value.source) &&
  !run.done[edge.consumer] &&
  captured_completed_unit_result_input_retained(value, edge_index, read)
}

///|
/// Recheck only the installed retention of an already admitted Reader.
/// This reads neither the producer's material nor its availability callback.
pub fn captured_completed_unit_result_input_retained(
  value : CapturedCompletedUnitResultHandoff,
  edge_index : Int32,
  read : @execution.ProducerRead,
) -> Bool {
  let run = value.unit.run
  guard (value.retained)() &&
    @graph.graph_data_at(run.graph, edge_index) is Some(edge) &&
    edge.producer == value.producer &&
    @graph.graph_result_input_port(run.graph, edge_index) is Ok(Some(port)) &&
    physical_equal(port, value.port) else {
    return false
  }
  match captured_operand_state(run, edge.consumer, edge_index) {
    Some((_, Prepared(staged) | LoanedReader(staged))) =>
      physical_equal(read, staged)
    Some((_, Committed)) =>
      run.lifetimes[edge.consumer].result_reads is Some(committed) &&
      @execution.producer_read_has_exact_output(read, value.source) &&
      committed.any(entry => {
        entry.input == edge.input &&
        physical_equal(entry.port, port) &&
        entry.binding is OrdinaryResultRead(binding) &&
        physical_equal(binding, @execution.producer_read_binding_identity(read))
      })
    Some((_, LoanedRelation(_, _) | LoanedCarrier(_))) | None => false
  }
}

///|
// Store only immutable facts of a loan already issued by the checked port.
// A managed bridge's Reader and live completion are not retained here.
fn record_captured_result_input(
  run : CapturedDAG,
  edge : DataEdge,
  port : @ports.ResultPort,
  binding : CapturedResultReadBinding,
  read : @execution.ProducerRead,
) -> Unit {
  let lifetime = run.lifetimes[edge.consumer]
  let bindings = match lifetime.result_reads {
    Some(value) => value
    None => {
      let value = []
      lifetime.result_reads = Some(value)
      value
    }
  }
  let record = {
    input: edge.input,
    producer_task: edge.producer,
    port,
    binding,
    view: @execution.producer_read_output_occurrence(read),
    producer: @execution.producer_read_source_occurrence(read),
  }
  for index, entry in bindings {
    if entry.input == edge.input {
      bindings[index] = record
      return
    }
  }
  bindings.push(record)
}

///|
/// Record the driver's exact, finished conversion against the admitted
/// managed slot before handing its Reader to the consumer.
pub fn[T] retain_captured_managed_result_view(
  run : CapturedDAG,
  execution : TaskExecution,
  input : Int32,
  bridge : @execution.ManagedProducerBridge[T],
  read : @execution.ProducerRead,
) -> Bool {
  let task = execution.task
  for index in 0..<@graph.graph_data_count(run.graph) {
    guard @graph.graph_data_at(run.graph, index) is Some(edge) &&
      edge.consumer == task &&
      edge.input == input else {
      continue
    }
    match @graph.graph_result_input_port(run.graph, index) {
      Ok(None) => return true
      Err(_) => return false
      Ok(Some(port)) => {
        // A plain managed bridge copies the checked producer in its existing
        // order. A Result's new order requires its exact finished export.
        if @ports.port_order_term_count(port) != 0 {
          return true
        }
        guard run.running is Some((active_task, active)) &&
          active_task == task &&
          physical_equal(active, execution) &&
          task_execution_matches(run, execution) &&
          captured_operand_state(run, task, index)
          is Some((_, LoanedRelation(_, loan))) &&
          @execution.managed_producer_bridge_matches_admitted_read(
            bridge, loan, read,
          ) else {
          return false
        }
        let identity = @execution.managed_input_binding_identity(loan)
        let actual = @execution.producer_read_binding_identity(read)
        if run.lifetimes[task].result_reads is Some(bindings) &&
          bindings.iter().find_first(entry => entry.input == input)
          is Some(saved) {
          return physical_equal(saved.port, port) &&
            saved.producer_task == edge.producer &&
            saved.binding is ManagedResultRead(previous, previous_read) &&
            physical_equal(identity, previous) &&
            physical_equal(actual, previous_read)
        }
        record_captured_result_input(
          run,
          edge,
          port,
          ManagedResultRead(identity, actual),
          read,
        )
        return true
      }
    }
  }
  true
}

///|
// Seal only the Result bindings the successfully committed task actually
// used. Admission-only or replaced records cannot survive this transition.
fn commit_captured_result_inputs(
  run : CapturedDAG,
  task : Int32,
  managed_inputs : Array[@execution.ManagedInputBinding]?,
) -> Unit {
  guard run.lifetimes[task].result_reads is Some(bindings) else { return }
  for index = bindings.length() - 1; index >= 0; index = index - 1 {
    let { input: port, binding, .. } = bindings[index]
    let admitted = managed_inputs.bind(inputs => inputs.get(port))
    let consumed = match binding {
      OrdinaryResultRead(original) =>
        run.inputs[task][port] is Some(read) &&
        physical_equal(
          @execution.producer_read_binding_identity(read),
          original,
        ) &&
        (match admitted {
          Some(input) =>
            @execution.managed_input_binding_has_original_reader(input, read)
          None =>
            managed_inputs is None && run.supplied_reads[task][port] is None
        })
      ManagedResultRead(original, _) =>
        admitted is Some(input) &&
        physical_equal(
          @execution.managed_input_binding_identity(input),
          original,
        )
    }
    if !consumed {
      ignore(bindings.remove(index))
    }
  }
}

///|
/// Stage the checked receiving port before registration or activation. Both
/// siblings borrow the same handoff. Return the actual task input position and
/// retained Read so the starting consumer can check its supplied input.
pub fn retain_captured_completed_unit_result_input(
  value : CapturedCompletedUnitResultHandoff,
  edge_index : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[(Int32, @execution.ProducerRead), RunIssue] {
  let run = value.unit.run
  guard next_captured_task(run) is Some(task) &&
    @graph.graph_data_at(run.graph, edge_index) is Some(edge) &&
    edge.consumer == task &&
    edge.producer == value.producer &&
    @graph.graph_result_input_port(run.graph, edge_index) is Ok(Some(port)) &&
    physical_equal(port, value.port) else {
    return Err(ForeignCandidate)
  }
  let pending = () => {
    next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    !captured_task_activation_pending(run) &&
    (value.retained)()
  }
  retain_captured_result_input_view(
    run,
    edge,
    port,
    value.source,
    pending,
    max_entries,
    max_name_bytes,
  ).map(read => (edge.input, read))
}

///|
// Admit the finished, ordered Result view once at its actual receiving edge.
// Whole and Effect pins retain their own export while the Task owns the read.
fn retain_captured_result_input_view(
  run : CapturedDAG,
  edge : DataEdge,
  port : @ports.ResultPort,
  source : @execution.CompletedOutput,
  pending : () -> Bool,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@execution.ProducerRead, RunIssue] {
  let task = edge.consumer
  guard pending() else { return Err(NotReady) }
  if run.inputs[task][edge.input] is Some(read) {
    guard @execution.producer_read_original_output(read) is Some(original) &&
      physical_equal(original, source) &&
      pending() &&
      run.inputs[task][edge.input] is Some(current) &&
      physical_equal(current, read) else {
      return Err(ForeignCandidate)
    }
    record_captured_result_input(
      run,
      edge,
      port,
      OrdinaryResultRead(@execution.producer_read_binding_identity(read)),
      read,
    )
    return Ok(read)
  }
  let read = match
    prepare_captured_pending_data_edge_read(
      run,
      edge,
      source,
      max_entries,
      max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard pending() && run.inputs[task][edge.input] is None else {
    return Err(NotReady)
  }
  run.inputs[task][edge.input] = Some(read)
  record_captured_result_input(
    run,
    edge,
    port,
    OrdinaryResultRead(@execution.producer_read_binding_identity(read)),
    read,
  )
  Ok(read)
}
