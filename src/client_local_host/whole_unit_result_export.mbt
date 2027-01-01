///|
/// Own the finished export borrowed by an original Unit's Artifact and its
/// receivers. A resident export retains its bridge; the caller owns the pins.
struct LocalWholeUnitResultExport {
  bridge : @execution.ManagedPublicationBridge[Int32]?
  export_preparation : @execution.CompletedResultRelationExportPreparation
  receipt : @execution.CompletedRelationExportReceipt
  handoff : @strategy.CapturedCompletedUnitResultHandoff
  mut closed : Bool
}

///|
pub(all) enum LocalWholeUnitResultExportIssue {
  ForeignOriginal
  Capacity
  Bridge(@execution.ManagedProducerBridgeIssue)
  Export(@execution.CompletedExportIssue)
  Handoff(@strategy.RunIssue)
}

///|
fn installed_unit_result_capacity_original(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  graph : @strategy.CheckedDAG,
) -> ClientLocalCapacityPlan? {
  match original_installed_run_preparation(owner, request) {
    Ok(PureManaged(_, prepared)) =>
      if installed_managed_preparation_admission_original(
          owner, prepared, request,
        )
        is Some(_) {
        match (owner.captured_preparation, owner.source_free_preparation) {
          (Some(plan), _) if physical_equal(plan.graph, graph) =>
            Some(plan.capacity_plan)
          (_, Some(plan)) if plan.owner is Pure(original) &&
            physical_equal(original, prepared) &&
            physical_equal(
              @publication_host.prepared_client_graph(original),
              graph,
            ) => Some(plan.capacity_plan)
          _ => None
        }
      } else {
        None
      }
    Ok(PlannedEffectManaged(_, plan)) if physical_equal(plan.graph, graph) &&
      effect_unit_publication_body(owner, plan, request) is Ok(_) =>
      Some(plan.capacity_plan)
    _ => None
  }
}

///|
/// Use the same adopted task metadata allowance for the Result receiver.
pub fn installed_unit_result_entry_limit(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  run : @strategy.CapturedDAG,
) -> Int32? {
  guard owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    installed_unit_result_capacity_original(
      owner,
      request,
      @strategy.captured_dag_graph(run),
    )
    is Some(plan) else {
    return None
  }
  plan.publication_entry_limits().map(limits => limits.0)
}

///|
/// Prepare the unconsumed receiver's exact producer view. Back the live
/// bridge, checked projection and export with the original Run's allowance
/// before copying rows or advancing the Result view.
pub fn prepare_local_unit_result_export(
  selected : LocalTaskPreparation,
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  unit : Int32,
  results : @strategy.CapturedCompletedUnitResults,
  index : Int32,
  quantum : Int32,
  max_rounds : Int32,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> Result[LocalWholeUnitResultExport, LocalWholeUnitResultExportIssue] {
  let graph = @strategy.captured_dag_graph(selected.run)
  let current = () => {
    local_task_preparation_matches(selected, selected.run, selected.task) &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, selected.run) &&
    @strategy.captured_completed_unit_results_match(results, selected.run, unit) &&
    installed_unit_result_capacity_original(owner, request, graph) is Some(_)
  }
  guard quantum > 0 &&
    max_rounds > 0 &&
    current() &&
    installed_unit_result_capacity_original(owner, request, graph) is Some(plan) &&
    @strategy.captured_completed_unit_result_at(results, index) is Some(borrow) else {
    return Err(ForeignOriginal)
  }
  let occurrence = @strategy.captured_any_result_borrow_occurrence(borrow)
  let port = @execution.managed_result_occurrence_port(occurrence)
  guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) else {
    return Err(ForeignOriginal)
  }
  guard client_node_publication_limits_original(
      plan.exports.wire.max_bytes,
      plan,
    )
    is Some(limits) else {
    return Err(Capacity)
  }
  let managed = if @strategy.captured_any_result_borrow_requires_managed_export(
      borrow,
    ) {
    guard @strategy.graph_stage_target_task(
        graph,
        unit,
        @results.port_target(port),
      )
      is Some(producer) &&
      selected.tasks.get(producer) is Some(Some(task)) &&
      task.result_read() is Some(producer) &&
      @strategy.captured_any_result_borrow_matches_managed(
        borrow,
        producer.completed,
      ) &&
      (producer.material)() is Some(material) else {
      return Err(ForeignOriginal)
    }
    guard @execution.managed_publication_bridge_result_geometry(
        producer.completed,
        material,
        occurrence,
        plan.exports.wire.max_columns,
        plan.exports.wire.max_bytes,
      )
      is Some((geometry, _)) else {
      return Err(Capacity)
    }
    Some((producer, geometry))
  } else {
    None
  }
  let input = @results.port_input(port)
  guard @pipeline.schema_at(
      @pipeline.producer_pipeline(input),
      @pipeline.producer_target(input),
    )
    is Some(source_schema) else {
    return Err(ForeignOriginal)
  }
  guard local_whole_producer_result_limits(
      plan,
      limits,
      port,
      managed
      .map(value => value.1.entries)
      .unwrap_or(@schema.field_count(source_schema)),
      rows,
    )
    is Some(limits) else {
    return Err(Capacity)
  }
  guard completed_unit_result_view_capacity(
      borrow,
      rows,
      managed.map(value => value.1),
    )
    is Some(capacity) &&
    fund(capacity) else {
    return Err(Capacity)
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let view : @execution.CompletedResultViewLimits = {
    max_fields: limits.max_result_fields,
    max_mapping_work: limits.max_result_mapping_work,
    max_order_work: limits.max_result_order_work,
    max_workspace_entries: limits.max_result_workspace_entries,
  }
  let (backing, preparation) = match managed {
    None => {
      let opened = match
        @strategy.start_captured_completed_unit_pinned_export(
          results,
          index,
          view,
          limits.max_rows,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        ) {
        Ok(opened) => opened
        Err(issue) => return Err(Export(issue))
      }
      (@strategy.PinnedUnitResultExport(opened), Ok(opened.preparation))
    }
    Some((producer, geometry)) => {
      let (bridge, output) = match
        prepare_publication_bridge_for_original(
          selected.available,
          producer,
          geometry.row,
          geometry.entries,
          geometry.name_bytes,
          limits,
        ) {
        Ok(value) => value
        Err(MissingOutput) => return Err(ForeignOriginal)
        Err(Bridge(issue)) => return Err(Bridge(issue))
      }
      (
        @strategy.ResidentUnitResultExport(producer.completed, bridge),
        @execution.start_completed_result_relation_export(
          output,
          occurrence,
          view,
          limits.max_rows,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        ),
      )
    }
  }
  let opened = match preparation {
    Ok(value) => {
      let opened = finish_local_whole_unit_result_export(
        value, backing, results, index, rows, quantum, max_rounds, current, fund,
      )
      if opened is Err(_) {
        @execution.cancel_completed_result_relation_export(value) |> ignore
      }
      opened
    }
    Err(issue) => Err(Export(issue))
  }
  if opened is Err(_) {
    if local_unit_result_backing_bridge(backing) is Some(bridge) {
      @execution.close_managed_publication_bridge(bridge)
    }
  }
  opened
}

///|
// Final Named Result sizing can be too narrow for this producer. Construct
// its view bounds from its own checked port and already measured rows under
// the same installed execution, value and wire policy.
fn local_whole_producer_result_limits(
  plan : ClientLocalCapacityPlan,
  limits : @publication_host.PublicationOutputExportLimits,
  port : @results.ResultPort,
  columns : Int32,
  rows : Int32,
) -> @publication_host.PublicationOutputExportLimits? {
  let width = @schema.field_count(@results.port_schema(port))
  let terms = @results.port_order_term_count(port)
  let workspace = rows.to_int64() *
    (if terms == 0 || rows < 2 { 1L } else { 2L }) +
    terms.to_int64()
  guard client_local_result_port_mapping_work(
      width,
      columns,
      @results.port_projection_count(port),
      terms,
    )
    is Some(mapping) &&
    rows >= 0 &&
    rows <= plan.execution.rows.max_rows &&
    width <= plan.exports.wire.max_columns &&
    workspace <= 2147483647L &&
    mapping <= plan.execution.max_work &&
    rows <= plan.execution.max_work else {
    return None
  }
  Some({
    ..limits,
    max_result_fields: width,
    max_result_mapping_work: mapping,
    max_result_order_work: if terms == 0 {
      rows
    } else {
      plan.execution.max_work
    },
    max_result_workspace_entries: workspace.to_int(),
    max_rows: rows,
    // The public envelope may describe another port. The producer's
    // rows and schema retain the installed codec ceilings.
    payload_wire: {
      ..limits.payload_wire,
      max_columns: width,
      max_bytes: plan.exports.wire.max_bytes,
    },
    logical_wire: {
      ..limits.logical_wire,
      max_columns: width,
      max_bytes: plan.exports.wire.max_bytes,
    },
    schema: {
      ..limits.schema,
      max_fields: width,
      max_bytes: client_node_publication_schema_bytes(),
    },
  })
}

///|
/// Use the producer's checked view for each private Effect capture. The
/// public Result envelope is still used for publication and may be narrower.
pub fn installed_effect_captured_result_limits(
  plan : ClientInstalledEffectManagedPlan,
  borrow : @strategy.CapturedAnyResultBorrow,
  limits : @publication_host.PublicationOutputExportLimits,
) -> @publication_host.PublicationOutputExportLimits? {
  guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) else {
    return None
  }
  let port = @execution.managed_result_occurrence_port(
    @strategy.captured_any_result_borrow_occurrence(borrow),
  )
  let capacity = plan.capacity_plan
  let columns = @strategy.captured_any_result_borrow_cell_output(borrow)
    .map(@execution.completed_column_count)
    .unwrap_or(capacity.exports.wire.max_columns)
  local_whole_producer_result_limits(capacity, limits, port, columns, rows)
}

///|
fn finish_local_whole_unit_result_export(
  preparation : @execution.CompletedResultRelationExportPreparation,
  backing : @strategy.CapturedCompletedUnitResultExportBacking[Int32],
  results : @strategy.CapturedCompletedUnitResults,
  index : Int32,
  rows : Int32,
  quantum : Int32,
  max_rounds : Int32,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> Result[LocalWholeUnitResultExport, LocalWholeUnitResultExportIssue] {
  let (_, receipt) = match
    finish_measured_unit_result_export(
      preparation,
      rows,
      Iter::repeat(quantum).take(max_rounds),
      current,
      fund,
      (stream, fund_row, fund_references, _) => {
        @execution.next_completed_output_export(
          stream,
          before_emit=Some(fund_row),
          before_measure=Some(fund_row),
          fund_references=Some(fund_references),
        ).map(row => row is Some(_))
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @strategy.prepare_captured_completed_unit_result_handoff(
      results, index, backing, preparation, receipt,
    ) {
    Ok(handoff) if current() =>
      Ok({
        bridge: local_unit_result_backing_bridge(backing),
        export_preparation: preparation,
        receipt,
        handoff,
        closed: false,
      })
    value => {
      @execution.cancel_completed_relation_export_receipt(receipt)
      match value {
        Ok(_) => Err(ForeignOriginal)
        Err(issue) => Err(Handoff(issue))
      }
    }
  }
}

///|
// Run both Unit exporters over the same measured writer. The caller supplies
// its existing polling allowance and any additional per-row read it requires.
fn finish_measured_unit_result_export(
  preparation : @execution.CompletedResultRelationExportPreparation,
  rows : Int32,
  polls : Iter[Int32],
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity) -> Bool,
  read_row : (
    @execution.CompletedOutputExport,
    (@execution.ExecutionCapacity) -> Bool,
    (Int64, Int64) -> Bool,
    (Int32, Int32, Int32) -> Bool,
  ) -> Result[Bool, @execution.CompletedExportIssue],
) -> Result[
  (@execution.CompletedOutputExport, @execution.CompletedRelationExportReceipt),
  LocalWholeUnitResultExportIssue,
] {
  // Stream quotes are relative to the same view/import reservation. The
  // callback adds retained deltas and keeps the peak of concurrent workspace.
  let mut covered = 0L
  let mut refused = false
  let reserve = fn(retained, execution) {
    if retained == 0L && execution <= covered {
      return true
    }
    guard @execution.execution_capacity(retained, execution) is Some(quote) &&
      fund(quote) else {
      refused = true
      return false
    }
    covered = Int64::max(covered, execution) - retained
    true
  }
  let funded_issue = fn(issue) -> LocalWholeUnitResultExportIssue {
    if refused {
      Capacity
    } else {
      Export(issue)
    }
  }
  let fund_metadata = capacity => {
    reserve(0L, @execution.execution_capacity_execution_bytes(capacity))
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let mut ready = false
  for quantum in polls {
    match
      @execution.advance_completed_result_relation_export(
        preparation,
        quantum,
        before_metadata=Some(fund_metadata),
      ) {
      Ok((true, _)) => {
        ready = true
        break
      }
      Ok((false, _)) => ()
      Err(issue) => return Err(funded_issue(issue))
    }
  }
  if !ready {
    return Err(Capacity)
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let stream = match
    @execution.finish_completed_result_relation_export_preparation(preparation) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  let mut stream_finished = false
  defer (if !stream_finished {
    @execution.cancel_completed_output_export(stream)
  })
  guard @execution.completed_result_export_open_metadata_capacity(
      preparation, stream,
    )
    is Some(metadata) else {
    return Err(Capacity)
  }
  let metadata = @execution.execution_capacity_execution_bytes(metadata)
  let mut writer = 0L
  let fund_row = capacity => {
    writer = @execution.execution_capacity_execution_bytes(capacity)
    @execution.checked_preparation_add_product(metadata, writer, 1L)
    .map(bytes => reserve(0L, bytes))
    .unwrap_or(false)
  }
  let fund_references = (retained, scratch) => {
    @execution.checked_preparation_add_product(metadata, writer, 1L)
    .bind(bytes => {
      @execution.checked_preparation_add_product(bytes, scratch, 1L)
    })
    .bind(bytes => {
      @execution.checked_preparation_add_product(bytes, retained, 1L)
    })
    .map(bytes => reserve(retained, bytes))
    .unwrap_or(false)
  }
  let fund_decode = (bytes, nodes, depth) => {
    installed_effect_capture_row_decode_workspace(bytes, nodes, depth)
    .bind(capacity => {
      @execution.checked_preparation_add_product(metadata, writer, 1L).bind(coheld => {
        @execution.checked_preparation_add_product(
          coheld,
          @execution.execution_capacity_execution_bytes(capacity),
          1L,
        )
      })
    })
    .map(peak => reserve(0L, peak))
    .unwrap_or(false)
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let mut count = 0
  while true {
    match read_row(stream, fund_row, fund_references, fund_decode) {
      Ok(false) => break
      Ok(true) if count < rows => count += 1
      Ok(true) => return Err(Capacity)
      Err(issue) => return Err(funded_issue(issue))
    }
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let receipt = match
    @execution.finish_completed_relation_export(
      stream,
      before_finish=Some(fund_row),
    ) {
    Ok((value, _)) => value
    Err(issue) => return Err(funded_issue(issue))
  }
  stream_finished = true
  guard @execution.completed_result_export_retained_metadata_capacity(
      preparation, receipt,
    )
    is Some(survivors) &&
    @execution.completed_result_export_input_view_capacity(preparation)
    is Some(view) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(survivors),
      @execution.execution_capacity_retained_bytes(view),
      1L,
    )
    is Some(retained) &&
    @execution.execution_capacity(retained, retained) is Some(capacity) &&
    fund(capacity) else {
    @execution.cancel_completed_relation_export_receipt(receipt)
    return Err(Capacity)
  }
  if !current() {
    @execution.cancel_completed_relation_export_receipt(receipt)
    return Err(ForeignOriginal)
  }
  Ok((stream, receipt))
}

///|
/// Borrow the original selected export. The DAG still owns receiver selection.
pub fn LocalWholeUnitResultExport::handoff(
  self : Self,
) -> @strategy.CapturedCompletedUnitResultHandoff? {
  if self.closed {
    None
  } else {
    Some(self.handoff)
  }
}

///|
/// Retire the export and its converted view after the last borrower releases.
pub fn LocalWholeUnitResultExport::close(self : Self) -> Unit {
  if !self.closed {
    self.closed = true
    @execution.cancel_completed_relation_export_receipt(self.receipt)
    @execution.cancel_completed_result_relation_export(self.export_preparation)
    |> ignore
    if self.bridge is Some(bridge) {
      @execution.close_managed_publication_bridge(bridge)
    }
  }
}

///|
fn local_unit_result_backing_bridge(
  backing : @strategy.CapturedCompletedUnitResultExportBacking[Int32],
) -> @execution.ManagedPublicationBridge[Int32]? {
  match backing {
    @strategy.ResidentUnitResultExport(_, bridge) => Some(bridge)
    @strategy.PinnedUnitResultExport(_) => None
  }
}
