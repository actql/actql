///|
/// An Effect Result export owns its preparation and any resident bridge.
/// The caller still owns the original pins, Compute and physical funding.
struct LocalValuesEffectResultExport {
  available : () -> Bool
  captured : @strategy.CapturedEffectRunDAG
  owner : LocalValuesEffectResultOwner
  exported : @strategy.CapturedEffectLocalResultExport
  bridge : @execution.ManagedPublicationBridge[Int32]?
  mut closed : Bool
}

///|
priv enum LocalValuesEffectResultOwner {
  EffectInputs(@strategy.CapturedEffectInputs)
  Preconsumer(@strategy.CapturedEffectLocalUnitInputs)
}

///|
pub(all) enum LocalValuesEffectResultExportIssue {
  MissingOutput
  ForeignInput
  MissingResult
  Bridge(@execution.ManagedProducerBridgeIssue)
  Export(@execution.CompletedExportIssue)
  Binding(@strategy.CapturedEffectLocalResultExportIssue)
  UnitPreparation(ClientEffectUnitPreparationIssue)
  PinnedUnitPreparation(ClientEffectUnitPreparationIssue)
}

///|
/// A producer table lends managed completions only from its exact run.
struct LocalResultProducerLoans {
  inventory : LocalResultProducerInventory
}

///|
priv enum LocalResultProducerInventory {
  NoLocalProducer
  LocalProducerTable(
    @strategy.CapturedDAG,
    Ref[Bool],
    (Int32) -> ValuesResultRead?,
  )
}

///|
/// An Effect can borrow an original pin before any local producer exists.
pub fn no_local_result_producer() -> LocalResultProducerLoans {
  { inventory: NoLocalProducer, }
}

///|
priv enum LocalResultExportOriginal {
  PinnedResult
  ResidentResult(Ref[Bool], ValuesResultRead)
}

///|
pub fn LocalValuesExecution::original_result_loans(
  self : Self,
) -> LocalResultProducerLoans {
  { inventory: LocalProducerTable(self.run, self.available, self.tasks.0), }
}

///|
pub fn[Output] LocalValuesTaskExecutionScope::original_result_loans(
  self : Self[Output],
) -> LocalResultProducerLoans {
  match self.retained_results {
    Some((available, lookup)) =>
      { inventory: LocalProducerTable(self.run, available, lookup), }
    None => no_local_result_producer()
  }
}

///|
/// Select the exact pin or the producer retained by the same Run. A failed
/// Resident loan is terminal for this export and cannot fall back to cells.
fn select_local_result_export_original(
  borrow : @strategy.CapturedAnyResultBorrow,
  run : @strategy.CapturedDAG,
  producers : LocalResultProducerLoans,
) -> Result[LocalResultExportOriginal, LocalValuesEffectResultExportIssue] {
  if !@strategy.captured_any_result_borrow_requires_managed_export(borrow) {
    return Ok(PinnedResult)
  }
  guard producers.inventory is LocalProducerTable(original, available, lookup) else {
    return Err(MissingOutput)
  }
  guard physical_equal(original, run) else { return Err(ForeignInput) }
  let task = @strategy.captured_any_result_borrow_task(borrow)
  guard available.val && lookup(task) is Some(producer) else {
    return Err(MissingOutput)
  }
  guard @strategy.captured_any_result_borrow_matches_managed(
    borrow,
    producer.completed,
  ) else {
    return Err(ForeignInput)
  }
  Ok(ResidentResult(available, producer))
}

///|
/// Export the selected local Result occurrence from the same completed Values
/// generation. Local Result indexes come from the original captured inventory;
/// a public Named Result index, equal row bytes or another Run cannot replace it.
pub fn LocalValuesExecution::prepare_effect_result_export(
  self : LocalValuesExecution,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  local_result : Int32,
  row_limits : @execution.RetainedRowDecodeLimits,
  bridge_max_entries : Int32,
  bridge_max_name_bytes : Int32,
  limits : @publication_host.PublicationOutputExportLimits,
  before_row~ : ((String) -> Bool)? = None,
  reserve_row_copy~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  guard self.available.val else { return Err(MissingOutput) }
  guard physical_equal(@strategy.captured_effect_run_dag(captured), self.run) else {
    return Err(ForeignInput)
  }
  open_effect_input_result_export(
    captured,
    inputs,
    local_result,
    self.original_result_loans(),
    row_limits,
    bridge_max_entries,
    bridge_max_name_bytes,
    limits,
    before_row~,
    reserve_row_copy~,
  )
}

///|
/// Use the original Effect input and its producer table to open one export.
pub fn open_effect_input_result_export(
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  index : Int32,
  producers : LocalResultProducerLoans,
  row_limits : @execution.RetainedRowDecodeLimits,
  bridge_max_entries : Int32,
  bridge_max_name_bytes : Int32,
  limits : @publication_host.PublicationOutputExportLimits,
  before_row~ : ((String) -> Bool)?,
  reserve_row_copy~ : ((Int64, Int64) -> Bool)?,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  guard @strategy.captured_effect_inputs_match_run(inputs, captured) else {
    return Err(ForeignInput)
  }
  guard @strategy.captured_effect_local_result_at(inputs, index) is Some(result) else {
    return Err(MissingResult)
  }
  let original = select_local_result_export_original(
    @strategy.captured_effect_local_result_borrow(result),
    @strategy.captured_effect_run_dag(captured),
    producers,
  )
  let owner = EffectInputs(inputs)
  match original {
    Ok(PinnedResult) =>
      @strategy.start_captured_effect_local_result_export(
        inputs,
        index,
        local_effect_result_view_limits(limits),
        limits.max_rows,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      )
      .map(exported => {
        available: () => true,
        captured,
        owner,
        exported,
        bridge: None,
        closed: false,
      })
      .map_err(issue => Binding(issue))
    Ok(ResidentResult(available, producer)) =>
      open_effect_resident_result_export(
        available,
        producer,
        captured,
        owner,
        index,
        result,
        row_limits,
        bridge_max_entries,
        bridge_max_name_bytes,
        limits,
        before_row~,
        reserve_row_copy~,
      )
    Err(issue) => Err(issue)
  }
}

///|
/// A preconsumer export also owns the Unit's pending input obligations.
pub fn open_effect_unit_result_export(
  run : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
  producers : LocalResultProducerLoans,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  guard @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured) else {
    return Err(ForeignInput)
  }
  guard @strategy.captured_effect_local_unit_result_at(inputs, index)
    is Some(result) else {
    return Err(MissingResult)
  }
  let original = select_local_result_export_original(
    @strategy.captured_effect_local_result_borrow(result),
    @strategy.captured_effect_run_dag(captured),
    producers,
  )
  let owner = Preconsumer(inputs)
  match original {
    Ok(PinnedResult) =>
      prepare_installed_effect_model_unit_result_export(
        run, plan, request, captured, inputs, index,
      )
      .map(exported => {
        available: () => true,
        captured,
        owner,
        exported,
        bridge: None,
        closed: false,
      })
      .map_err(issue => PinnedUnitPreparation(issue))
    Ok(ResidentResult(available, producer)) => {
      guard (producer.material)() is Some(material) else {
        return Err(MissingOutput)
      }
      let (geometry, limits) = match
        installed_effect_model_unit_managed_export(
          run,
          plan,
          request,
          captured,
          inputs,
          index,
          producer.completed,
          material,
        ) {
        Ok(value) => value
        Err(issue) => return Err(UnitPreparation(issue))
      }
      let exported = match
        open_effect_resident_result_export(
          available,
          producer,
          captured,
          owner,
          index,
          result,
          geometry.row,
          geometry.entries,
          geometry.name_bytes,
          limits,
          before_row=None,
          reserve_row_copy=None,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        @strategy.retain_captured_effect_local_unit_result_pending_inputs(
          exported.exported,
          plan.capacity_plan.dispatch_entries,
          plan.capacity_plan.dispatch_name_bytes,
        ) {
        Ok(_) => Ok(exported)
        Err(issue) => {
          exported.close()
          Err(Binding(issue))
        }
      }
    }
    Err(issue) => Err(issue)
  }
}

///|
fn local_effect_result_view_limits(
  limits : @publication_host.PublicationOutputExportLimits,
) -> @execution.CompletedResultViewLimits {
  {
    max_fields: limits.max_result_fields,
    max_mapping_work: limits.max_result_mapping_work,
    max_order_work: limits.max_result_order_work,
    max_workspace_entries: limits.max_result_workspace_entries,
  }
}

///|
fn open_effect_resident_result_export(
  available : Ref[Bool],
  producer : ValuesResultRead,
  captured : @strategy.CapturedEffectRunDAG,
  owner : LocalValuesEffectResultOwner,
  index : Int32,
  result : @strategy.CapturedEffectLocalResult,
  row_limits : @execution.RetainedRowDecodeLimits,
  bridge_max_entries : Int32,
  bridge_max_name_bytes : Int32,
  limits : @publication_host.PublicationOutputExportLimits,
  before_row~ : ((String) -> Bool)?,
  reserve_row_copy~ : ((Int64, Int64) -> Bool)?,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  let (bridge, output) = match
    prepare_publication_bridge_for_original(
      available,
      producer,
      row_limits,
      bridge_max_entries,
      bridge_max_name_bytes,
      limits,
      before_row~,
      reserve_row_copy~,
    ) {
    Ok(value) => value
    Err(MissingOutput) => return Err(MissingOutput)
    Err(Bridge(issue)) => return Err(Bridge(issue))
  }
  bind_effect_result_export(
    available,
    captured,
    owner,
    index,
    result,
    producer.completed,
    bridge,
    output,
    limits,
  )
}

///|
fn bind_effect_result_export(
  available : Ref[Bool],
  captured : @strategy.CapturedEffectRunDAG,
  owner : LocalValuesEffectResultOwner,
  local_result : Int32,
  result : @strategy.CapturedEffectLocalResult,
  completed : @execution.ManagedCompletedOutput[Int32],
  bridge : @execution.ManagedPublicationBridge[Int32],
  output : @execution.CompletedOutput,
  limits : @publication_host.PublicationOutputExportLimits,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  let occurrence = @strategy.captured_any_result_borrow_occurrence(
    @strategy.captured_effect_local_result_borrow(result),
  )
  let preparation = match
    @execution.start_completed_result_relation_export(
      output,
      occurrence,
      local_effect_result_view_limits(limits),
      limits.max_rows,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    ) {
    Ok(value) => value
    Err(issue) => {
      @execution.close_managed_publication_bridge(bridge)
      return Err(Export(issue))
    }
  }
  let binding = match owner {
    EffectInputs(inputs) =>
      @strategy.bind_captured_effect_local_result_managed_export(
        inputs, local_result, completed, bridge, preparation,
      )
    Preconsumer(inputs) =>
      @strategy.bind_captured_effect_local_unit_result_managed_export(
        inputs, local_result, completed, bridge, preparation,
      )
  }
  let exported = match binding {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_completed_result_relation_export(preparation) |> ignore
      @execution.close_managed_publication_bridge(bridge)
      return Err(Binding(issue))
    }
  }
  let value : LocalValuesEffectResultExport = {
    available: () => available.val,
    captured,
    owner,
    exported,
    bridge: Some(bridge),
    closed: false,
  }
  if value.captured_export() is None {
    value.close()
    return Err(MissingOutput)
  }
  Ok(value)
}

///|
fn LocalValuesEffectResultOwner::matches(
  self : Self,
  captured : @strategy.CapturedEffectRunDAG,
) -> Bool {
  match self {
    EffectInputs(inputs) =>
      @strategy.captured_effect_inputs_match_run(inputs, captured)
    Preconsumer(inputs) =>
      @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured)
  }
}

///|
/// Borrow the existing export while its original execution/pins remain live.
/// The Artifact/Preview owners still admit the exact receipt and current Host
/// authorization remains an independent caller boundary.
pub fn LocalValuesEffectResultExport::captured_export(
  self : LocalValuesEffectResultExport,
) -> @strategy.CapturedEffectLocalResultExport? {
  let borrow = @strategy.captured_effect_local_result_borrow(
    @strategy.captured_effect_local_result_export_result(self.exported),
  )
  if self.closed ||
    !(self.available)() ||
    !self.owner.matches(self.captured) ||
    !@strategy.captured_any_result_borrow_available(borrow) {
    return None
  }
  // Availability may call the physical holding. No callback follows this
  // final original lifetime fence; released aliases cannot escape as live.
  if self.closed || !(self.available)() || !self.owner.matches(self.captured) {
    return None
  }
  let retained = match self.owner {
    EffectInputs(inputs) =>
      @strategy.captured_effect_local_result_export_retained(
        inputs,
        self.exported,
      )
    Preconsumer(inputs) =>
      @strategy.captured_effect_local_unit_result_export_retained(
        inputs,
        self.exported,
      )
  }
  if retained {
    Some(self.exported)
  } else {
    None
  }
}

///|
/// Retire only this export and bridge. Input pins and the original execution
/// retain their own cleanup responsibility, including after a failed capture.
pub fn LocalValuesEffectResultExport::close(
  self : LocalValuesEffectResultExport,
) -> Unit {
  if !self.closed {
    self.closed = true
    @execution.cancel_completed_result_relation_export(
      @strategy.captured_effect_local_result_export_preparation(self.exported),
    )
    |> ignore
    if self.bridge is Some(bridge) {
      @execution.close_managed_publication_bridge(bridge)
    }
  }
}
