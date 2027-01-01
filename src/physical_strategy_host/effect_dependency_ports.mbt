///|
/// A checked local Result needed by an Effect's complete semantic Manifest.
/// The capture uses the ordinary Result borrow; this is not a second ledger.
struct CapturedEffectLocalResult {
  stage : Int32
  task : Int32
  borrow : CapturedAnyResultBorrow
}

///|
/// Root dependency evidence must refer to the exact still-retained capture,
/// not another source with equal logical rows or the same checked Program.
pub fn captured_effect_local_result_matches_source(
  inputs : CapturedEffectInputs,
  result : CapturedEffectLocalResult,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  if !inputs.live ||
    inputs.run.captured.stopped ||
    result.stage < 0 ||
    !inputs.run.captured.graph.is_capture_task(result.task) ||
    result.task != result.stage ||
    !inputs.local_results.any(value => physical_equal(value, result)) ||
    !captured_any_result_borrow_available(result.borrow) {
    return false
  }
  match result.borrow.kind {
    Source(value) =>
      @query.captured_source_relation_identity_matches_source(
        identity,
        value.source,
      ) &&
      physical_equal(value.run, inputs.run.captured)
    _ => false
  }
}

///|
// Inspect the SAME captured acquisition retained by this Run. Equal logical
// rows, a reused Prepared owner, or an evidence object's CID cannot substitute
// for that original capture. The callback may retire the Run synchronously.
fn captured_effect_original_acquisition_matches(
  run : CapturedDAG,
  unit : Int32,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  if run.stopped || unit < 0 {
    return false
  }
  let graph = run.graph
  if graph.is_capture_task(unit) {
    guard run.original_sources.get(unit).bind(value => value) is Some(source) else {
      return false
    }
    return @query.captured_source_relation_identity_matches_source(
        identity, source,
      ) &&
      !run.stopped
  }
  // Whole Sources supply checked inputs, not completed task slots. Retain
  // their exact original read binding; consuming that input does not erase
  // the provenance of an independently retained computed Result.
  for slot in graph.supplied_slots_iter() {
    if graph_task_unit_index(graph, slot.consumer) != Some(unit) {
      continue
    }
    if run.supplied_reads
      .get(slot.consumer)
      .bind(values => values.get(slot.input).bind(value => value))
      is Some(read) &&
      @query.captured_source_relation_identity_has_input_binding(identity, read) {
      return !run.stopped
    }
  }
  false
}

///|
/// Match acquisition provenance, not a computed Result's physical output.
/// Result export/currentness and publication admission remain separate duties.
pub fn captured_effect_inputs_acquired_source_matches(
  inputs : CapturedEffectInputs,
  unit : Int32,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  inputs.live &&
  captured_effect_original_acquisition_matches(
    inputs.run.captured,
    unit,
    identity,
  ) &&
  inputs.live
}

///|
/// Select complete local Manifests only for Effect source Units and their
/// imported Result ancestry. Exact checked import owners determine edges;
/// caller-authored dependency CIDs or task masks are not accepted.
fn effect_dependency_ports(
  value : CheckedEffectComputationDAG,
  max_results : Int32,
  max_work : Int32,
  max_depth : Int32,
) -> Result[Array[CheckedLocalUnitResultPort], RunIssue] {
  if max_results < 0 {
    return Err(PreviewWorkLimit)
  }
  let (depth, remaining) = match
    effect_dependency_depth_inventory(value, max_work, max_depth, None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let work = remaining
  materialize_effect_dependency_ports(value, depth, max_results, work)
}

///|
fn materialize_effect_dependency_ports(
  value : CheckedEffectComputationDAG,
  depth : Array[Int32],
  max_results : Int32,
  remaining : Int32,
) -> Result[Array[CheckedLocalUnitResultPort], RunIssue] {
  let graph = value.graph_value()
  let program = graph.program_value()
  let count = @checked.unit_count(program)
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(@checked.incoming_gates(program)),
  )
  let wiring = @context.program_incoming_wiring(incoming)
  let mut work = remaining
  let output : Array[CheckedLocalUnitResultPort] = []
  for stage in 0..<count {
    if depth[stage] < 0 {
      continue
    }
    guard @results.wiring_stage_at(wiring, stage) is Some(ports) else {
      return Err(ForeignCandidate)
    }
    let publications = @results.stage_port_publications(ports)
    let results = @ports.port_count(publications)
    if results > max_results - output.length() || results > work {
      return Err(PreviewWorkLimit)
    }
    work -= results
    match
      append_checked_local_unit_result_ports(graph, stage, publications, output) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(output)
}

///|
pub fn captured_effect_local_result_count(
  value : CapturedEffectInputs,
) -> Int32 {
  if value.live {
    value.local_results.length()
  } else {
    0
  }
}

///|
pub fn captured_effect_local_result_at(
  value : CapturedEffectInputs,
  index : Int32,
) -> CapturedEffectLocalResult? {
  if !captured_effect_inputs_current(value) {
    return None
  }
  value.local_results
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
pub fn captured_effect_local_result_stage(
  value : CapturedEffectLocalResult,
) -> Int32 {
  value.stage
}

///|
pub fn captured_effect_local_result_task(
  value : CapturedEffectLocalResult,
) -> Int32 {
  value.task
}

///|
/// Resolve a member to its exact checked local Result occurrence, not just
/// another Result with the same shape or bytes.
pub fn captured_effect_local_result_matches_member(
  inputs : CapturedEffectInputs,
  local_index : Int32,
  member_index : Int32,
) -> Bool {
  guard captured_effect_local_result_at(inputs, local_index) is Some(result) &&
    captured_effect_input_at(inputs, member_index) is Some(input) else {
    return false
  }
  result.stage == captured_effect_input_stage(input) &&
  @execution.managed_result_occurrence_name(
    captured_any_result_borrow_occurrence(result.borrow),
  ) ==
  @execution.managed_result_occurrence_name(
    captured_effect_input_occurrence(input),
  ) &&
  captured_any_result_borrows_share_view(
    result.borrow,
    captured_effect_input_borrow(input),
  )
}

///|
pub fn captured_effect_local_result_borrow(
  value : CapturedEffectLocalResult,
) -> CapturedAnyResultBorrow {
  value.borrow
}

///|
/// Exact preparation custody for one local Result export. A receipt from
/// another Result or another traversal cannot replace this preparation.
struct CapturedEffectLocalResultExport {
  owner : CapturedEffectLocalResultExportOwner
  result : CapturedEffectLocalResult
  preparation : @execution.CompletedResultRelationExportPreparation
  derived_retained : (() -> Bool)?
  mut receiving_view : CapturedEffectResultReceivingView
}

///|
priv enum CapturedEffectResultReceivingView {
  ViewUnprepared
  ViewPreparing
  ViewReady(@execution.CompletedOutput)
}

///|
priv enum CapturedEffectLocalResultExportOwner {
  EffectInputs(CapturedEffectInputs)
  LocalUnit(CapturedEffectLocalUnitInputs)
}

///|
pub(all) enum CapturedEffectLocalResultExportIssue {
  MissingResult
  ForeignOutput
  Export(@execution.CompletedExportIssue)
}

///|
pub fn start_captured_effect_local_result_export(
  inputs : CapturedEffectInputs,
  index : Int32,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
  converted_output? : @execution.CompletedOutput,
) -> Result[
  CapturedEffectLocalResultExport,
  CapturedEffectLocalResultExportIssue,
] {
  guard captured_effect_local_result_at(inputs, index) is Some(result) else {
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
      converted_output?,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  Ok({
    owner: EffectInputs(inputs),
    result,
    preparation,
    derived_retained: None,
    receiving_view: ViewUnprepared,
  })
}

///|
/// The resident adapter supplies a physical bridge, not a replacement Result
/// identity. Ownership and generation are checked before accepting its export.
pub fn[T] bind_captured_effect_local_result_managed_export(
  inputs : CapturedEffectInputs,
  index : Int32,
  output : @execution.ManagedCompletedOutput[T],
  bridge : @execution.ManagedPublicationBridge[T],
  preparation : @execution.CompletedResultRelationExportPreparation,
) -> Result[
  CapturedEffectLocalResultExport,
  CapturedEffectLocalResultExportIssue,
] {
  guard captured_effect_local_result_at(inputs, index) is Some(result) else {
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
    owner: EffectInputs(inputs),
    result,
    preparation,
    derived_retained: Some(() => {
      @execution.managed_publication_bridge_retained(bridge)
    }),
    receiving_view: ViewUnprepared,
  })
}

///|
/// Recheck the original derived-view fence after availability callbacks. This
/// is separate from the longer-lived original captured Result retention.
fn captured_effect_local_result_export_derived_retained(
  value : CapturedEffectLocalResultExport,
) -> Bool {
  match value.derived_retained {
    Some(retained) => retained()
    None => true
  }
}

///|
pub fn captured_effect_local_result_export_preparation(
  value : CapturedEffectLocalResultExport,
) -> @execution.CompletedResultRelationExportPreparation {
  value.preparation
}

///|
/// Retain the checked Result occurrence through receipt admission. Equal
/// bytes, names, and CIDs do not replace exact export identity or liveness.
pub fn captured_effect_local_result_export_matches_receipt(
  inputs : CapturedEffectInputs,
  value : CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  match value.owner {
    EffectInputs(owner) =>
      physical_equal(owner, inputs) &&
      inputs.live &&
      captured_any_result_borrow_available(value.result.borrow) &&
      @execution.completed_result_export_preparation_matches_receipt(
        value.preparation,
        receipt,
      )
    LocalUnit(_) => false
  }
}

///|
pub fn captured_effect_local_result_export_result(
  value : CapturedEffectLocalResultExport,
) -> CapturedEffectLocalResult {
  value.result
}

///|
/// Callback-free lifetime fence for this same Effect input/export pair after
/// physical availability/current callbacks. This issues no availability,
/// authorization or receipt, and does not acquire or copy a pin inventory.
pub fn captured_effect_local_result_export_retained(
  inputs : CapturedEffectInputs,
  value : CapturedEffectLocalResultExport,
) -> Bool {
  match value.owner {
    EffectInputs(owner) =>
      physical_equal(owner, inputs) &&
      inputs.live &&
      inputs.pins.live &&
      inputs.table_pins.live &&
      captured_any_result_borrow_retained(value.result.borrow)
    LocalUnit(_) => false
  }
}

///|
pub(all) enum CapturedEffectLocalResultOrigin {
  OriginalSourceResult
  OriginalComputedResult
}

///|
/// Match the checked producer in the graph actually opened by this
/// capture. A Source task also needs the exact admitted Query receipt.
pub fn captured_effect_local_result_export_origin(
  value : CapturedEffectLocalResultExport,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
  receipts : Iter[@query.CapturedSourceRelationIdentity],
) -> CapturedEffectLocalResultOrigin? {
  let run = match value.owner {
    EffectInputs(inputs) if inputs.live => inputs.run
    LocalUnit(inputs) if inputs.live && inputs.unit == unit => inputs.run
    _ => return None
  }
  let checked = run.checked
  let run = run.captured
  let result = value.result
  let graph = run.graph
  guard !run.stopped &&
    physical_equal(checked.computation, computation) &&
    result.stage == unit &&
    captured_any_result_borrow_retained(result.borrow) &&
    graph_stage_target_task(
      graph,
      unit,
      @ports.port_target(
        @execution.managed_result_occurrence_port(
          captured_any_result_borrow_occurrence(result.borrow),
        ),
      ),
    ) ==
    Some(result.task) else {
    return None
  }
  match result.borrow.kind {
    Source(source) => {
      guard source.task == result.task &&
        physical_equal(source.run, run) &&
        captured_effect_result_source_view_current(source) &&
        receipts.any(identity => {
          @query.captured_source_relation_identity_matches_source(
            identity,
            source.source,
          )
        }) &&
        captured_effect_result_source_view_current(source) &&
        (match value.owner {
          EffectInputs(inputs) => inputs.live
          LocalUnit(inputs) => inputs.live
        }) else {
        return None
      }
      Some(OriginalSourceResult)
    }
    Cells(_) | Resident(_) =>
      if graph.is_capture_task(result.task) {
        None
      } else {
        Some(OriginalComputedResult)
      }
  }
}

///|
/// The Result borrows the task's restricted view of the original capture.
/// The receipt matches its underlying completion, while this fence keeps
/// the same restricted view and pin current before and after the callback.
fn captured_effect_result_source_view_current(
  source : CapturedSourceResultBorrow,
) -> Bool {
  let run = source.run
  !run.stopped &&
  source.live &&
  run.graph.is_capture_task(source.task) &&
  run.sources.get(source.task) is Some(Some(view)) &&
  physical_equal(view, source.source)
}

///|
pub fn captured_effect_local_result_export_matches_computed_unit(
  value : CapturedEffectLocalResultExport,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
) -> Bool {
  captured_effect_local_result_export_origin(
    value,
    computation,
    unit,
    Iter::empty(),
  )
  is Some(OriginalComputedResult)
}

///|
/// Prove a named Result against the original completed Model Unit. Follow the
/// same committed input edges as the ordinary suffix check, stopping each
/// branch at its actual Model output. A JOIN must retain both sides.
pub fn captured_effect_model_unit_result_matches(
  value : CapturedEffectLocalResultExport,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
  originals : Array[(Int32, @execution.CompletedOutput)],
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  guard captured_effect_local_result_export_matches_computed_unit(
      value, computation, unit,
    ) &&
    (match value.owner {
      EffectInputs(inputs) =>
        captured_effect_local_result_export_matches_receipt(
          inputs, value, receipt,
        )
      LocalUnit(inputs) =>
        captured_effect_local_unit_result_export_matches_receipt(
          inputs, value, receipt,
        )
    }) else {
    return false
  }
  let run = match value.owner {
    EffectInputs(inputs) => inputs.run.captured
    LocalUnit(inputs) => inputs.run.captured
  }
  let task = value.result.task
  if originals.iter().find_first(original => original.0 == task)
    is Some((_, output)) &&
    !@execution.completed_relation_export_matches_output(receipt, output) {
    return false
  }
  captured_model_unit_outputs_match_committed_result(run, unit, task, originals) &&
  captured_effect_local_result_export_derived_retained(value) &&
  (match value.owner {
    EffectInputs(inputs) =>
      captured_effect_local_result_export_retained(inputs, value)
    LocalUnit(inputs) =>
      captured_effect_local_unit_result_export_retained(inputs, value)
  })
}

///|
/// Bind a serial post-Model Result to the original Model input actually read
/// by this captured Run. The completed Result is intentionally not the Model
/// boundary itself. This follows the original DAG's committed input edges,
/// including both JOIN ports. It issues no input, permission, current proof
/// or cleanup acknowledgement.
pub fn captured_effect_local_result_export_matches_model_suffix(
  value : CapturedEffectLocalResultExport,
  inputs : CapturedEffectInputs,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
  model_task : Int32,
  original : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  guard value.owner is EffectInputs(originals) &&
    physical_equal(originals, inputs) else {
    return false
  }
  captured_effect_local_result_export_matches_model_suffix_owner(
    value, computation, unit, model_task, original, receipt,
  )
}

///|
/// The same checked suffix proof before downstream Units finish. The original
/// Unit pin and receipt remain mandatory; no final Effect inventory is forged.
pub fn captured_effect_local_unit_result_export_matches_model_suffix(
  value : CapturedEffectLocalResultExport,
  inputs : CapturedEffectLocalUnitInputs,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
  model_task : Int32,
  original : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  guard value.owner is LocalUnit(originals) && physical_equal(originals, inputs) else {
    return false
  }
  captured_effect_local_result_export_matches_model_suffix_owner(
    value, computation, unit, model_task, original, receipt,
  )
}

///|
fn captured_effect_local_result_export_matches_model_suffix_owner(
  value : CapturedEffectLocalResultExport,
  computation : CheckedEffectComputationDAG,
  unit : Int32,
  model_task : Int32,
  original : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  guard captured_effect_local_result_export_matches_computed_unit(
    value, computation, unit,
  ) else {
    return false
  }
  let run = match value.owner {
    EffectInputs(inputs) => {
      if !inputs.live {
        return false
      }
      inputs.run.captured
    }
    LocalUnit(inputs) => {
      if !inputs.live {
        return false
      }
      inputs.run.captured
    }
  }
  let graph = run.graph
  let result = value.result
  guard !graph.is_capture_task(model_task) &&
    model_task < result.task &&
    graph_task_unit_index(graph, model_task) == Some(unit) &&
    run.done[model_task] &&
    run.done[result.task] else {
    return false
  }
  // The installed graph bounds this proof: visit at most its existing edges
  // once, and the strictly decreasing task order bounds path depth.
  let edges = @graph.graph_data_count(graph)
  guard captured_completion_derives_from(
      run,
      result.task,
      model_task,
      original,
      edges - 1,
      result.task - model_task,
      edges,
    ) &&
    @execution.completed_output_available(original) &&
    @execution.completed_result_export_preparation_matches_receipt(
      value.preparation,
      receipt,
    ) else {
    return false
  }
  // Original availability can call out. Keep only callback-free exact
  // alias/lifetime fences afterwards; revocation cannot leave a live path.
  (match value.owner {
    EffectInputs(inputs) => inputs.live
    LocalUnit(inputs) => inputs.live
  }) &&
  !run.stopped &&
  run.lifetimes[model_task].live &&
  run.lifetimes[result.task].live &&
  captured_recorded_output_matches(run, model_task, original) &&
  captured_effect_local_result_export_derived_retained(value) &&
  (match value.owner {
    EffectInputs(inputs) =>
      captured_effect_local_result_export_retained(inputs, value)
    LocalUnit(inputs) =>
      captured_effect_local_unit_result_export_retained(inputs, value)
  })
}

///|
fn effect_dependency_work(work : ((Int32) -> Bool)?, units : Int32) -> Bool {
  match work {
    Some(spend) => spend(units)
    None => true
  }
}

///|
fn effect_dependency_depth_inventory(
  value : CheckedEffectComputationDAG,
  max_work : Int32,
  max_depth : Int32,
  work_view : ((Int32) -> Bool)?,
) -> Result[(Array[Int32], Int32), RunIssue] {
  let graph = value.graph_value()
  let program = graph.program_value()
  let count = @checked.unit_count(program)
  if max_work < count || max_depth < 0 {
    return Err(PreviewWorkLimit)
  }
  let mut work = max_work - count
  if !effect_dependency_work(work_view, count) {
    return Err(PreviewWorkLimit)
  }
  let depth = Array::make(count, -1)
  for effect in graph.effect_members() {
    if work == 0 {
      return Err(PreviewWorkLimit)
    }
    if !effect_dependency_work(work_view, 1) {
      return Err(PreviewWorkLimit)
    }
    work -= 1
    match effect.input {
      @graph.ResultPort(source) => depth[source.stage] = 0
      @graph.TablePort(source) => depth[source.stage] = 0
      @graph.NoRelation => ()
    }
  }
  let identity = @checked.source_identity(program)
  // Checked imports point strictly backwards. Descending traversal also
  // propagates the longest path through shared dependencies, not merely the
  // first path that happens to visit a Unit.
  for stage = count - 1; stage >= 0; stage = stage - 1 {
    if depth[stage] < 0 {
      continue
    }
    let imports = @checked.unit_result_import_count(program, stage).unwrap()
    for index in 0..<imports {
      if work == 0 {
        return Err(PreviewWorkLimit)
      }
      if !effect_dependency_work(work_view, 1) {
        return Err(PreviewWorkLimit)
      }
      work -= 1
      let imported = @checked.unit_result_import_at(program, stage, index).unwrap()
      let site = @context.result_import_type_site(imported.row)
      guard site.stage == stage &&
        site.requirement is @context.Result(_, predecessor, _) else {
        return Err(ForeignCandidate)
      }
      let mut producer = None
      for candidate in 0..<stage {
        if work == 0 {
          return Err(PreviewWorkLimit)
        }
        if !effect_dependency_work(work_view, 1) {
          return Err(PreviewWorkLimit)
        }
        work -= 1
        if @context.program_identity_stage_at(identity, candidate)
          is Some(owner) &&
          physical_equal(owner, predecessor) {
          producer = Some(candidate)
          break
        }
      }
      guard producer is Some(producer) else { return Err(ForeignCandidate) }
      if depth[stage] >= max_depth {
        return Err(PreviewWorkLimit)
      }
      depth[producer] = Int32::max(depth[producer], depth[stage] + 1)
    }
  }
  Ok((depth, work))
}
