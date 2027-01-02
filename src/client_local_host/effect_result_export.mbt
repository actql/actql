///|
/// The existing Values execution's managed bridge and exact Effect Result
/// export. This facade owns only these private exports, never the caller's
/// input pins, Compute, publication, approval or original physical funding.
struct LocalValuesEffectResultExport {
  available : Ref[Bool]
  captured : @strategy.CapturedEffectRunDAG
  owner : LocalValuesEffectResultOwner
  exported : @strategy.CapturedEffectLocalResultExport
  bridge : @execution.ManagedPublicationBridge[Int32]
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
  let (producer, result) = match
    self.effect_result_export_original(captured, inputs, local_result) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (bridge, output) = match
    self.prepare_publication_bridge_for_original(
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
    self.available,
    captured,
    EffectInputs(inputs),
    local_result,
    result,
    producer.completed,
    bridge,
    output,
    limits,
  )
}

///|
/// A view of the original scheduler's completed producers. The scheduler
/// still owns the Task table and retires this view with that table.
struct LocalEffectResultRead {
  run : @strategy.CapturedDAG
  available : Ref[Bool]
  boundary : EffectResultReadBoundary
  lookup : (Int32) -> ValuesResultRead?
}

///|
priv enum EffectResultReadBoundary {
  BeforeConsumer(Int32)
  AfterProducer(Int32)
}

///|
fn LocalEffectResultRead::current(self : Self) -> Bool {
  self.available.val &&
  (match self.boundary {
    BeforeConsumer(task) => @strategy.next_captured_task(self.run) == Some(task)
    AfterProducer(task) => @strategy.captured_task_completed(self.run, task)
  })
}

///|
pub fn LocalTaskPreparation::effect_result_read(
  self : Self,
) -> LocalEffectResultRead? {
  guard local_task_preparation_matches(self, self.run, self.task) else {
    return None
  }
  Some({
    run: self.run,
    available: self.available,
    boundary: BeforeConsumer(self.task),
    lookup: task => {
      self.tasks.get(task).bind(slot => slot).bind(work => work.result_read())
    },
  })
}

///|
pub fn[Output] LocalValuesTaskExecutionScope::committed_effect_result_read(
  self : Self[Output],
  captured : @strategy.CapturedEffectRunDAG,
  task : Int32,
) -> LocalEffectResultRead? {
  guard physical_equal(self.run, @strategy.captured_effect_run_dag(captured)) &&
    @strategy.captured_task_completed(self.run, task) &&
    self.retained_results is Some((available, lookup)) &&
    available.val else {
    return None
  }
  Some({ run: self.run, available, boundary: AfterProducer(task), lookup, })
}

///|
/// Export through the same original producer table before a consumer starts
/// or immediately after an independent public Unit completes.
pub fn LocalEffectResultRead::prepare_effect_model_result_export(
  self : Self,
  run : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
) -> Result[LocalValuesEffectResultExport, LocalValuesEffectResultExportIssue] {
  guard self.current() &&
    physical_equal(self.run, @strategy.captured_effect_run_dag(captured)) &&
    @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured) else {
    return Err(ForeignInput)
  }
  guard @strategy.captured_effect_local_unit_result_at(inputs, index)
    is Some(result) else {
    return Err(MissingResult)
  }
  let task = @strategy.captured_effect_local_result_task(result)
  guard (self.lookup)(task) is Some(producer) &&
    (producer.material)() is Some(material) &&
    self.current() else {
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
  let (bridge, output) = match
    prepare_publication_bridge_for_original(
      self.available,
      producer,
      geometry.row,
      geometry.entries,
      geometry.name_bytes,
      limits,
    ) {
    Ok(value) => value
    Err(MissingOutput) => return Err(MissingOutput)
    Err(Bridge(issue)) => return Err(Bridge(issue))
  }
  bind_effect_result_export(
    self.available,
    captured,
    Preconsumer(inputs),
    index,
    result,
    producer.completed,
    bridge,
    output,
    limits,
  )
}

///|
fn LocalValuesExecution::effect_result_export_original(
  self : LocalValuesExecution,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  local_result : Int32,
) -> Result[
  (ValuesResultRead, @strategy.CapturedEffectLocalResult),
  LocalValuesEffectResultExportIssue,
] {
  if !self.available.val {
    return Err(MissingOutput)
  }
  if !physical_equal(@strategy.captured_effect_run_dag(captured), self.run) ||
    !@strategy.captured_effect_inputs_match_run(inputs, captured) {
    return Err(ForeignInput)
  }
  guard @strategy.captured_effect_local_result_at(inputs, local_result)
    is Some(result) else {
    return Err(MissingResult)
  }
  let task = @strategy.captured_effect_local_result_task(result)
  guard self.publication_original_for_task(task) is Some(producer) else {
    return Err(MissingOutput)
  }
  if !@strategy.captured_any_result_borrow_matches_managed(
      @strategy.captured_effect_local_result_borrow(result),
      producer.completed,
    ) {
    return Err(ForeignInput)
  }
  Ok((producer, result))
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
      {
        max_fields: limits.max_result_fields,
        max_mapping_work: limits.max_result_mapping_work,
        max_order_work: limits.max_result_order_work,
        max_workspace_entries: limits.max_result_workspace_entries,
      },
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
    available,
    captured,
    owner,
    exported,
    bridge,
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
    !self.available.val ||
    !self.owner.matches(self.captured) ||
    !@strategy.captured_any_result_borrow_available(borrow) {
    return None
  }
  // Availability may call the physical holding. No callback follows this
  // final original lifetime fence; released aliases cannot escape as live.
  if self.closed || !self.available.val || !self.owner.matches(self.captured) {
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
    @execution.close_managed_publication_bridge(self.bridge)
  }
}
