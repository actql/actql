///|
/// Complete checked Result inventory for one acquired dependency Unit. This
/// is ordinary Result-borrow custody, not the final Effect member inventory.
struct CapturedEffectLocalUnitInputs {
  run : CapturedEffectRunDAG
  unit : Int32
  results : Array[CapturedEffectLocalResult]
  pins : CapturedAnyResultOutputSet
  custody : CapturedEffectLocalUnitPinCustody
  mut live : Bool
}

///|
priv enum CapturedEffectLocalUnitPinCustody {
  OwnedUnitPins
  BorrowedUnitPins
}

///|
/// Capture a completed acquisition or computed Unit before its consumer executes.
/// The existing checked Effect ancestry selects all declared local Results;
/// a caller cannot provide a subset or borrow an unrelated Unit. No downstream
/// completion, Preview readiness or approval is inferred from this inventory.
pub fn pin_captured_effect_acquired_unit_results(
  run : CapturedEffectRunDAG,
  unit : Int32,
  max_pins : Int32,
  max_dependency_work~ : Int32 = 65536,
  max_dependency_depth~ : Int32 = 64,
) -> Result[CapturedEffectLocalUnitInputs, RunIssue] {
  let ports = match
    effect_acquired_unit_result_ports(
      run, unit, max_pins, max_dependency_work, max_dependency_depth,
    ) {
    Ok(ports) => ports
    Err(issue) => return Err(issue)
  }
  let requests = ports.map(port => (port.task, port.occurrence))
  let pins = match
    pin_captured_any_result_output_set(run.captured, requests, max_pins) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let results = ports.mapi((index, port) => {
    stage: port.stage,
    task: port.task,
    borrow: captured_any_result_output_set_borrow_at(pins, index).unwrap(),
  })
  Ok({ run, unit, results, pins, custody: OwnedUnitPins, live: true, })
}

///|
fn effect_acquired_unit_result_ports(
  run : CapturedEffectRunDAG,
  unit : Int32,
  max_pins : Int32,
  max_dependency_work : Int32,
  max_dependency_depth : Int32,
) -> Result[Array[CheckedLocalUnitResultPort], RunIssue] {
  let remaining = match
    require_captured_local_unit_completion(
      run.captured,
      unit,
      max_dependency_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let all = match
    effect_dependency_ports(
      run.checked.computation,
      4096,
      remaining,
      max_dependency_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ports = all.filter(port => port.stage == unit)
  if ports.is_empty() || ports.length() > max_pins {
    return Err(PreviewWorkLimit)
  }
  Ok(ports)
}

///|
/// Borrow a completed Unit's exact Result ports for Effect publication. The
/// original Unit alone can return the physical pins.
pub fn borrow_captured_effect_acquired_unit_results(
  run : CapturedEffectRunDAG,
  unit : Int32,
  original : CapturedCompletedUnitResults,
  max_pins : Int32,
) -> Result[CapturedEffectLocalUnitInputs, RunIssue] {
  guard captured_completed_unit_results_match(original, run.captured, unit) else {
    return Err(ForeignCandidate)
  }
  let ports = match effect_acquired_unit_result_ports(run, unit, max_pins, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard ports.length() == captured_completed_unit_result_count(original) else {
    return Err(ForeignCandidate)
  }
  let results = []
  for index, port in ports {
    guard captured_completed_unit_result_at(original, index) is Some(borrow) &&
      physical_equal(
        @execution.managed_result_occurrence_port(
          captured_any_result_borrow_occurrence(borrow),
        ),
        @execution.managed_result_occurrence_port(port.occurrence),
      ) else {
      return Err(ForeignCandidate)
    }
    results.push({ stage: unit, task: port.task, borrow, })
  }
  guard captured_completed_unit_results_match(original, run.captured, unit) else {
    return Err(ForeignCandidate)
  }
  Ok({
    run,
    unit,
    results,
    pins: original.pins,
    custody: BorrowedUnitPins,
    live: true,
  })
}

///|
pub fn captured_effect_local_unit_inputs_match_computation(
  inputs : CapturedEffectLocalUnitInputs,
  computation : CheckedEffectComputationDAG,
) -> Bool {
  inputs.live &&
  !inputs.run.captured.stopped &&
  physical_equal(inputs.run.checked.computation, computation)
}

///|
/// The original live Result pin belongs to this checked computation and Unit.
pub fn captured_effect_local_unit_inputs_match_unit(
  inputs : CapturedEffectLocalUnitInputs,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
) -> Bool {
  captured_effect_local_unit_inputs_match_computation(inputs, computation) &&
  inputs.pins.live &&
  inputs.unit == unit
}

///|
/// The retained Unit and final input inventory must come from the SAME Run.
/// This reads only original aliases/lifetime flags; it grants no new pin.
pub fn captured_effect_local_unit_inputs_match_inputs(
  unit : CapturedEffectLocalUnitInputs,
  inputs : CapturedEffectInputs,
) -> Bool {
  unit.live &&
  inputs.live &&
  !unit.run.captured.stopped &&
  physical_equal(unit.run, inputs.run)
}

///|
/// Callback-free original export fence after physical availability checks.
pub fn captured_effect_local_unit_result_export_retained(
  inputs : CapturedEffectLocalUnitInputs,
  exported : CapturedEffectLocalResultExport,
) -> Bool {
  match exported.owner {
    LocalUnit(original) =>
      physical_equal(original, inputs) &&
      inputs.live &&
      inputs.pins.live &&
      captured_any_result_borrow_retained(exported.result.borrow) &&
      captured_effect_local_result_export_derived_retained(exported)
    EffectInputs(_) => false
  }
}

///|
pub fn captured_effect_local_unit_inputs_run_definition_cid(
  inputs : CapturedEffectLocalUnitInputs,
) -> String? {
  if !inputs.live {
    return None
  }
  Some(
    @publication.publication_contract_identity(
      @effect_binding.effect_program_run_definition(inputs.run.checked.run),
    ),
  )
}

///|
pub fn captured_effect_local_unit_result_count(
  inputs : CapturedEffectLocalUnitInputs,
) -> Int32 {
  if inputs.live {
    inputs.results.length()
  } else {
    0
  }
}

///|
pub fn captured_effect_local_unit_result_at(
  inputs : CapturedEffectLocalUnitInputs,
  index : Int32,
) -> CapturedEffectLocalResult? {
  if !inputs.live || inputs.run.captured.stopped {
    return None
  }
  inputs.results
  .get(index)
  .bind(result => {
    if captured_any_result_borrow_available(result.borrow) {
      Some(result)
    } else {
      None
    }
  })
}

///|
pub fn captured_effect_local_unit_result_matches_source(
  inputs : CapturedEffectLocalUnitInputs,
  result : CapturedEffectLocalResult,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  if !inputs.live ||
    inputs.run.captured.stopped ||
    result.stage != inputs.unit ||
    result.task != inputs.unit ||
    !inputs.results.any(value => physical_equal(value, result)) ||
    !captured_any_result_borrow_available(result.borrow) {
    return false
  }
  match result.borrow.kind {
    Source(value) =>
      physical_equal(value.run, inputs.run.captured) &&
      @query.captured_source_relation_identity_matches_source(
        identity,
        value.source,
      )
    _ => false
  }
}

///|
/// The original Unit inventory retains this exact acquisition. This supplies
/// provenance only; a later computed Result must keep its own live export.
pub fn captured_effect_local_unit_acquired_source_matches(
  inputs : CapturedEffectLocalUnitInputs,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  inputs.live &&
  captured_effect_original_acquisition_matches(
    inputs.run.captured,
    inputs.unit,
    identity,
  ) &&
  inputs.live
}

///|
pub fn release_captured_effect_local_unit_inputs(
  inputs : CapturedEffectLocalUnitInputs,
) -> Bool {
  if !inputs.live {
    return false
  }
  let released = match inputs.custody {
    OwnedUnitPins => release_captured_any_result_output_set(inputs.pins)
    BorrowedUnitPins => true
  }
  if released {
    inputs.live = false
  }
  released
}

///|
pub fn start_captured_effect_local_unit_result_export(
  inputs : CapturedEffectLocalUnitInputs,
  index : Int32,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[
  CapturedEffectLocalResultExport,
  CapturedEffectLocalResultExportIssue,
] {
  guard captured_effect_local_unit_result_at(inputs, index) is Some(result) else {
    return Err(MissingResult)
  }
  let preparation = match
    start_captured_any_result_borrow_export(
      result.borrow,
      result_view,
      max_rows,
      values,
      payload_wire,
      logical_wire,
      schema_limits,
      max_batch_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  Ok({
    owner: LocalUnit(inputs),
    result,
    preparation,
    derived_retained: None,
    receiving_view: ViewUnprepared,
  })
}

///|
/// Reuse the original managed generation and bridge for this preconsumer Unit.
/// Neither an equal completion nor a final Effect inventory can replace its pin.
pub fn[T] bind_captured_effect_local_unit_result_managed_export(
  inputs : CapturedEffectLocalUnitInputs,
  index : Int32,
  output : @execution.ManagedCompletedOutput[T],
  bridge : @execution.ManagedPublicationBridge[T],
  preparation : @execution.CompletedResultRelationExportPreparation,
) -> Result[
  CapturedEffectLocalResultExport,
  CapturedEffectLocalResultExportIssue,
] {
  guard captured_effect_local_unit_result_at(inputs, index) is Some(result) else {
    return Err(MissingResult)
  }
  if !captured_any_result_borrow_matches_managed(result.borrow, output) ||
    !@execution.managed_publication_bridge_matches_result_export(
      bridge,
      output,
      preparation,
      captured_any_result_borrow_occurrence(result.borrow),
    ) {
    return Err(ForeignOutput)
  }
  Ok({
    owner: LocalUnit(inputs),
    result,
    preparation,
    derived_retained: Some(() => {
      @execution.managed_publication_bridge_retained(bridge)
    }),
    receiving_view: ViewUnprepared,
  })
}

///|
pub fn captured_effect_local_unit_result_export_matches_receipt(
  inputs : CapturedEffectLocalUnitInputs,
  value : CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  match value.owner {
    LocalUnit(owner) =>
      physical_equal(owner, inputs) &&
      inputs.live &&
      captured_any_result_borrow_available(value.result.borrow) &&
      @execution.completed_result_export_preparation_matches_receipt(
        value.preparation,
        receipt,
      )
    EffectInputs(_) => false
  }
}

///|
pub fn captured_effect_local_unit_inputs_match_run(
  inputs : CapturedEffectLocalUnitInputs,
  run : CapturedEffectRunDAG,
) -> Bool {
  inputs.live && !run.captured.stopped && physical_equal(inputs.run, run)
}

///|
/// Prove use of the producer's pinned Result in the existing receiving Task.
/// No read is lent from the pin while issuing this evidence.
pub fn captured_effect_local_unit_result_reaches_task(
  inputs : CapturedEffectLocalUnitInputs,
  borrow : CapturedAnyResultBorrow,
  original : @graph.CheckedOperandProvenance,
  edge : Int32,
  consumer : Int32,
  output : @execution.CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  let run = inputs.run.captured
  inputs.live &&
  inputs.results.any(result => {
    captured_any_result_borrows_share_view(result.borrow, borrow)
  }) &&
  @graph.graph_result_input_port(run.graph, edge) is Ok(Some(port)) &&
  physical_equal(
    port,
    @execution.managed_result_occurrence_port(
      captured_any_result_borrow_occurrence(borrow),
    ),
  ) &&
  captured_effect_result_operand_matches(
    run, original, edge, consumer, output, max_depth, max_work,
  )
}

///|
// The exact receiving operand already proves a direct Result loan. Only
// an inherited Result needs committed edges through an earlier receiver.
fn captured_effect_result_operand_matches(
  run : CapturedDAG,
  original : @graph.CheckedOperandProvenance,
  edge : Int32,
  consumer : Int32,
  output : @execution.CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  captured_operand_completion_matches(run, original, consumer, output) &&
  (
    original.operand_edge(run.graph, consumer) == Some(edge) ||
    captured_result_input_reaches_task(
      run, original, edge, consumer, max_depth, max_work,
    )
  )
}

///|
/// For a checked imported Result ancestry, retain the SAME Run's original
/// Source at its actual producer Unit. This does not promote that Source to
/// the consuming Unit or grant a read; the caller still proves the import edge.
pub fn captured_effect_local_unit_source_ancestor_matches(
  inputs : CapturedEffectLocalUnitInputs,
  producer_unit : Int32,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  inputs.live &&
  captured_effect_original_acquisition_matches(
    inputs.run.captured,
    producer_unit,
    identity,
  ) &&
  inputs.live
}

///|
/// Reuse the SAME managed bridge as an original pending consumer input. The
/// captured managed completion remains in outputs; no task is replayed or
/// relabelled as a materialized producer. Repeated input occurrences retain
/// their distinct receiving bindings in the existing Run input inventory.
pub fn retain_captured_effect_local_unit_result_pending_input(
  value : CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
  edge_index : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  fund_view : (@execution.ExecutionCapacity) -> Bool,
) -> Result[Unit, CapturedEffectLocalResultExportIssue] {
  let cached = value.receiving_view
  if cached is ViewPreparing {
    return Err(ForeignOutput)
  }
  // Receipt availability and funding can reenter the same Result owner.
  // Keep the previously issued view while the checked receiver borrows it.
  value.receiving_view = ViewPreparing
  defer (if value.receiving_view is ViewPreparing {
    value.receiving_view = cached
  })
  guard value.owner is LocalUnit(inputs) &&
    captured_effect_local_unit_result_export_retained(inputs, value) &&
    @execution.completed_result_export_preparation_matches_receipt(
      value.preparation,
      receipt,
    ) else {
    return Err(ForeignOutput)
  }
  let run = inputs.run.captured
  let borrow = value.result.borrow
  let port = @execution.managed_result_occurrence_port(
    captured_any_result_borrow_occurrence(borrow),
  )
  guard @graph.graph_data_at(run.graph, edge_index) is Some(edge) &&
    edge.producer == value.result.task &&
    @graph.graph_result_input_port(run.graph, edge_index) is Ok(Some(original)) &&
    physical_equal(original, port) else {
    return Err(ForeignOutput)
  }
  let derived = value.derived_retained
  let current = () => {
    inputs.live &&
    inputs.pins.live &&
    !run.stopped &&
    captured_any_result_borrow_retained(borrow) &&
    derived.map(available => available()).unwrap_or(true)
  }
  let pending = () => {
    next_captured_task(run) == Some(edge.consumer) &&
    run.managed_selections[edge.consumer] is None &&
    !captured_task_activation_pending(run) &&
    current()
  }
  guard pending() else { return Err(ForeignOutput) }
  let source = match cached {
    ViewReady(source) => source
    ViewPreparing => return Err(ForeignOutput)
    ViewUnprepared => {
      let capacity = @execution.completed_result_export_input_view_capacity(
        value.preparation,
      ).bind(view => {
        @execution.preparation_representation_cost({
          record_headers: 1L,
          reference_slots: 1L,
          scalar_words: 0L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        })
        .bind(bytes => @execution.execution_capacity(bytes, bytes))
        .bind(state => @execution.add_execution_capacity(view, state))
      })
      guard capacity is Some(capacity) && fund_view(capacity) else {
        return Err(Export(Admission(CaptureLimit)))
      }
      guard pending() &&
        @execution.completed_relation_export_original_source(receipt)
        is Some(producer) &&
        @execution.borrow_completed_result_export_input(
          value.preparation,
          receipt,
          producer,
          current,
        )
        is Some(source) else {
        return Err(ForeignOutput)
      }
      source
    }
  }
  let staged = retain_captured_result_input_view(
    run, edge, port, source, pending, max_entries, max_name_bytes,
  )
  if staged is Ok(_) {
    value.receiving_view = if cached is ViewReady(_) {
      cached
    } else {
      ViewReady(source)
    }
  }
  staged.map(_ => ()).map_err(_ => ForeignOutput)
}
