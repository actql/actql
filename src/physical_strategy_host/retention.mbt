///|
priv struct TaskLifetime {
  mut live : Bool
  mut pins : Int32
  // Sealed only by successful completion; survives row/execution reclamation.
  mut completion : CapturedTaskCompletion?
  mut result_reads : Array[CapturedResultRead]?
  mut source_order : CapturedTaskSourceOrder?
}

///|
// Retain the checked slot, binding token and occurrence data. The live Read,
// its publication hold and its row order still belong to their original owner.
priv struct CapturedResultRead {
  input : Int32
  producer_task : Int32
  port : @ports.ResultPort
  binding : CapturedResultReadBinding
  view : @execution.CompletedOutputOccurrence
  producer : @execution.CompletedOutputOccurrence
}

///|
priv enum CapturedResultReadBinding {
  OrdinaryResultRead(@execution.ProducerBindingIdentity)
  ManagedResultRead(
    @execution.ManagedInputBindingIdentity,
    @execution.ProducerBindingIdentity,
  )
}

///|
priv enum CapturedTaskSourceOrder {
  OrderedReceipt(Int32, @query.CapturedInputSource)
  SourceResidual(Array[CapturedSourceResidual])
}

///|
fn TaskLifetime::retain_source_residual(
  self : Self,
  entry : CapturedSourceResidual,
) -> Unit {
  match self.source_order {
    Some(SourceResidual(previous)) => previous.push(entry)
    _ => self.source_order = Some(SourceResidual([entry]))
  }
}

///|
/// A bounded borrow of one exact materialized task completion. Closing the
/// ordinary output port revokes new borrows, but cannot release its allocation
/// while a consumer still owns this pin. The original completion must also
/// remain available. A pin alone does not grant cell access; that is checked
/// by the cell-only entry point. Managed resident material needs its own
/// physical owner and is not admitted through this port.
struct CapturedOutputPin {
  run : CapturedDAG
  task : Int32
  output : @execution.CompletedOutput
  mut live : Bool
}

///|
/// One exact checked Result occurrence together with its live physical pin.
/// Neither a caller-provided name nor a second occurrence can relabel the
/// borrowed producer. This is input custody, not public egress or Effect
/// mutation authority.
struct CapturedResultBorrow {
  occurrence : @execution.ManagedResultOccurrence
  pin : CapturedOutputPin
}

///|
priv enum CapturedResidentReference {
  Managed(@execution.ManagedCompletionReference)
  Carrier(@execution.CarrierManagedCompletionReference)
}

///|
/// A checked Result consumer pin for a resident generation. The installed
/// Host keeps the concrete output and must present it again at a typed use
/// boundary. This pin retains the physical allocation but does not expose
/// rows, establish a logical CID, or authorize Effect use or public egress.
struct CapturedResidentResultBorrow {
  occurrence : @execution.ManagedResultOccurrence
  pin : CapturedResidentGenerationPin
}

///|
/// One pin on the existing task lifetime. Result and private Table inputs
/// share its ceiling, physical-release predicate and allocation owner.
priv struct CapturedResidentGenerationPin {
  run : CapturedDAG
  task : Int32
  reference : CapturedResidentReference
  mut live : Bool
}

///|
priv enum CapturedAnyResultKind {
  Cells(CapturedResultBorrow)
  Resident(CapturedResidentResultBorrow)
  Source(CapturedSourceResultBorrow)
}

///|
priv struct CapturedSourceResultBorrow {
  run : CapturedDAG
  task : Int32
  source : @query.CapturedInputSource
  occurrence : @execution.ManagedResultOccurrence
  mut live : Bool
}

///|
/// Representation-neutral physical custody of one checked Result. The
/// concrete managed output remains with its installed Host until typed use.
struct CapturedAnyResultBorrow {
  kind : CapturedAnyResultKind
}

///|
/// Atomic pin acquisition for all Result consumers of one operation.
struct CapturedAnyResultOutputSet {
  borrows : Array[CapturedAnyResultBorrow]
  mut live : Bool
}

///|
/// All-or-nothing retention of checked Result occurrences. This owns only
/// physical input liveness; it does not authorize disclosure or an Effect.
struct CapturedResultOutputSet {
  borrows : Array[CapturedResultBorrow]
  mut live : Bool
}

///|
/// Borrow an exact checked Result occurrence from its completed task. This
/// remains Host-private retention, not permission to disclose the Result or
/// use it as an Effect input. A different Program owner cannot relabel it.
fn pin_captured_result_completion_internal(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
  require_cells : Bool,
  admission~ : CapturedEffectPinAdmission? = None,
) -> Result[CapturedOutputPin, RunIssue] {
  let owner = @execution.managed_result_occurrence_owner(occurrence)
  let port = @execution.managed_result_occurrence_port(occurrence)
  let target = @ports.port_target(port)
  guard run.graph.owners_at(task) is Some(actual) &&
    physical_equal(actual, owner) else {
    return Err(ForeignCandidate)
  }
  if captured_task_target(run, task) != Some(target) {
    return Err(UnsupportedGraph)
  }
  let pin = match
    pin_captured_task_completion_internal(
      run,
      task,
      target,
      max_pins,
      require_cells,
      admission~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let output = captured_output_pin_materialized(pin)
  if !@execution.completed_output_matches_port(output, owner, target) {
    if admission is None {
      release_captured_output_pin(pin) |> ignore
    }
    return Err(ForeignCandidate)
  }
  Ok(pin)
}

///|
pub fn pin_captured_result_output(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
) -> Result[CapturedOutputPin, RunIssue] {
  pin_captured_result_completion_internal(run, task, occurrence, max_pins, true)
}

///|
pub fn borrow_captured_result_output(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
) -> Result[CapturedResultBorrow, RunIssue] {
  pin_captured_result_output(run, task, occurrence, max_pins).map(pin => {
    occurrence,
    pin,
  })
}

///|
/// Retain the exact checked completion for a bounded representation
/// conversion. A non-cell completion still requires the installed Host to
/// present and verify its physical bytes before publication can export rows.
pub fn borrow_captured_result_completion(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
) -> Result[CapturedResultBorrow, RunIssue] {
  pin_captured_result_completion_internal(
    run, task, occurrence, max_pins, false,
  ).map(pin => { occurrence, pin, })
}

///|
pub fn captured_result_borrow_occurrence(
  borrow : CapturedResultBorrow,
) -> @execution.ManagedResultOccurrence {
  borrow.occurrence
}

///|
pub fn captured_result_borrow_output(
  borrow : CapturedResultBorrow,
) -> @execution.CompletedOutput {
  captured_output_pin_materialized(borrow.pin)
}

///|
/// A retained Result is usable only while its own consumer pin and the
/// producer completion are both live. Another consumer's pin cannot revive
/// this borrow after release.
pub fn captured_result_borrow_available(borrow : CapturedResultBorrow) -> Bool {
  @execution.completed_output_available(captured_result_borrow_output(borrow))
}

///|
/// Compare original physical custody without reading or relabeling payloads.
pub fn captured_result_borrow_matches_run(
  borrow : CapturedResultBorrow,
  run : CapturedDAG,
) -> Bool {
  physical_equal(borrow.pin.run, run) &&
  captured_result_borrow_available(borrow)
}

///|
pub fn release_captured_result_borrow(borrow : CapturedResultBorrow) -> Bool {
  release_captured_output_pin(borrow.pin)
}

///|
fn resident_result_borrow_ready(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
) -> Result[Unit, RunIssue] {
  let owner = @execution.managed_result_occurrence_owner(occurrence)
  let target = @ports.port_target(
    @execution.managed_result_occurrence_port(occurrence),
  )
  resident_generation_borrow_ready(run, task, owner, target, max_pins)
}

///|
fn resident_generation_borrow_ready(
  run : CapturedDAG,
  task : Int32,
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
  max_pins : Int32,
) -> Result[Unit, RunIssue] {
  if max_pins <= 0 || task < 0 || task >= run.outputs.length() {
    return Err(ForeignCandidate)
  }
  guard run.graph.owners_at(task) is Some(actual) &&
    physical_equal(actual, owner) &&
    captured_task_target(run, task) == Some(target) else {
    return Err(ForeignCandidate)
  }
  if !task_done(run, task) || !run.lifetimes[task].live {
    return Err(NotReady)
  }
  Ok(())
}

///|
/// Pin the exact managed generation without expanding it into cell rows.
/// The Host must retain the concrete output and recheck this borrow before
/// each consumer use, including after an asynchronous wait.
pub fn[T] borrow_captured_managed_result_output(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  output : @execution.ManagedCompletedOutput[T],
  max_pins : Int32,
) -> Result[CapturedResidentResultBorrow, RunIssue] {
  let borrow = match
    borrow_captured_resident_result_reference(run, task, occurrence, max_pins) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !captured_resident_result_borrow_matches_managed(borrow, output) {
    release_captured_resident_result_borrow(borrow) |> ignore
    return Err(ForeignCandidate)
  }
  Ok(borrow)
}

///|
/// Pin one exact Carrier-managed generation under the same task accounting.
pub fn borrow_captured_carrier_result_output(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  output : @execution.CarrierManagedCompletedOutput,
  max_pins : Int32,
) -> Result[CapturedResidentResultBorrow, RunIssue] {
  let borrow = match
    borrow_captured_resident_result_reference(run, task, occurrence, max_pins) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !captured_resident_result_borrow_matches_carrier(borrow, output) {
    release_captured_resident_result_borrow(borrow) |> ignore
    return Err(ForeignCandidate)
  }
  Ok(borrow)
}

///|
fn borrow_captured_resident_result_reference(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
  admission~ : CapturedEffectPinAdmission? = None,
) -> Result[CapturedResidentResultBorrow, RunIssue] {
  match resident_result_borrow_ready(run, task, occurrence, max_pins) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  acquire_captured_resident_generation_pin(run, task, max_pins, admission~).map(pin => {
      occurrence,
      pin,
    },
  )
}

///|
/// Call only after exact checked-owner, target and task completion validation.
fn acquire_captured_resident_generation_pin(
  run : CapturedDAG,
  task : Int32,
  max_pins : Int32,
  admission~ : CapturedEffectPinAdmission? = None,
) -> Result[CapturedResidentGenerationPin, RunIssue] {
  let reference = match run.outputs[task] {
    Some(Managed(value)) => CapturedResidentReference::Managed(value)
    Some(CarrierManaged(value)) => CapturedResidentReference::Carrier(value)
    _ => return Err(UnsupportedGraph)
  }
  let available = match reference {
    Managed(value) => @execution.managed_completed_reference_available(value)
    Carrier(value) =>
      @execution.carrier_managed_completed_reference_available(value)
  }
  if !available {
    return Err(NotReady)
  }
  match acquire_captured_task_pin(run, task, max_pins, admission) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  Ok({ run, task, reference, live: true, })
}

///|
pub fn captured_resident_result_borrow_available(
  borrow : CapturedResidentResultBorrow,
) -> Bool {
  captured_resident_generation_pin_available(borrow.pin)
}

///|
fn captured_resident_generation_pin_available(
  pin : CapturedResidentGenerationPin,
) -> Bool {
  if !pin.live {
    return false
  }
  match pin.reference {
    Managed(reference) =>
      @execution.managed_completed_reference_available(reference)
    Carrier(reference) =>
      @execution.carrier_managed_completed_reference_available(reference)
  }
}

///|
pub fn[T] captured_resident_result_borrow_matches_managed(
  borrow : CapturedResidentResultBorrow,
  output : @execution.ManagedCompletedOutput[T],
) -> Bool {
  match borrow.pin.reference {
    Managed(reference) =>
      captured_resident_result_borrow_available(borrow) &&
      @execution.managed_completed_reference_matches(reference, output) &&
      @execution.managed_completed_output_matches_port(
        output,
        @execution.managed_result_occurrence_owner(borrow.occurrence),
        @ports.port_target(
          @execution.managed_result_occurrence_port(borrow.occurrence),
        ),
      )
    Carrier(_) => false
  }
}

///|
pub fn captured_resident_result_borrow_matches_carrier(
  borrow : CapturedResidentResultBorrow,
  output : @execution.CarrierManagedCompletedOutput,
) -> Bool {
  match borrow.pin.reference {
    Carrier(reference) =>
      captured_resident_result_borrow_available(borrow) &&
      @execution.carrier_managed_completed_reference_matches(reference, output) &&
      @execution.carrier_managed_completed_output_matches_port(
        output,
        @execution.managed_result_occurrence_owner(borrow.occurrence),
        @ports.port_target(
          @execution.managed_result_occurrence_port(borrow.occurrence),
        ),
      )
    Managed(_) => false
  }
}

///|
pub fn captured_resident_result_borrow_occurrence(
  borrow : CapturedResidentResultBorrow,
) -> @execution.ManagedResultOccurrence {
  borrow.occurrence
}

///|
pub fn release_captured_resident_result_borrow(
  borrow : CapturedResidentResultBorrow,
) -> Bool {
  release_captured_resident_generation_pin(borrow.pin)
}

///|
fn release_captured_resident_generation_pin(
  pin : CapturedResidentGenerationPin,
) -> Bool {
  if !pin.live || pin.run.effect_pin_admission is Some(_) {
    return false
  }
  pin.live = false
  pin.run.lifetimes[pin.task].pins -= 1
  collect_captured_retention(pin.run)
  true
}

///|
/// Borrow the representation committed by the checked producer. A managed
/// reference is sufficient to pin physical custody; the installed Host must
/// still present the concrete output at its later typed export boundary.
pub fn borrow_captured_any_result_output(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
) -> Result[CapturedAnyResultBorrow, RunIssue] {
  borrow_captured_any_result_output_in_admission(
    run,
    task,
    occurrence,
    max_pins,
    None,
  )
}

///|
fn borrow_captured_any_result_output_in_admission(
  run : CapturedDAG,
  task : Int32,
  occurrence : @execution.ManagedResultOccurrence,
  max_pins : Int32,
  admission : CapturedEffectPinAdmission?,
) -> Result[CapturedAnyResultBorrow, RunIssue] {
  if task < 0 || task >= run.outputs.length() {
    return Err(ForeignCandidate)
  }
  if run.graph.is_capture_task(task) && run.sources[task] is Some(source) {
    if max_pins <= 0 || !run.lifetimes[task].live {
      return Err(NotReady)
    }
    guard @query.captured_source_matches_result(source, occurrence) else {
      return Err(ForeignCandidate)
    }
    match acquire_captured_task_pin(run, task, max_pins, admission) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    return Ok({ kind: Source({ run, task, source, occurrence, live: true, }), })
  }
  // A restored Transfer root has an admitted materialized completion rather
  // than a live acquisition handle. Borrow its exact checked occurrence via
  // the existing cell owner; never reopen the original Source to obtain a pin.
  if run.graph.is_capture_task(task) && run.outputs[task] is None {
    return Err(ForeignCandidate)
  }
  match run.outputs[task] {
    Some(Materialized(_)) =>
      pin_captured_result_completion_internal(
        run,
        task,
        occurrence,
        max_pins,
        true,
        admission~,
      ).map(pin => { kind: Cells({ occurrence, pin, }), })
    Some(Managed(_)) | Some(CarrierManaged(_)) =>
      borrow_captured_resident_result_reference(
        run,
        task,
        occurrence,
        max_pins,
        admission~,
      ).map(borrow => { kind: Resident(borrow), })
    None => Err(NotReady)
  }
}

///|
pub fn captured_any_result_borrow_occurrence(
  borrow : CapturedAnyResultBorrow,
) -> @execution.ManagedResultOccurrence {
  match borrow.kind {
    Cells(value) => captured_result_borrow_occurrence(value)
    Resident(value) => captured_resident_result_borrow_occurrence(value)
    Source(value) => value.occurrence
  }
}

///|
pub fn captured_any_result_borrow_available(
  borrow : CapturedAnyResultBorrow,
) -> Bool {
  match borrow.kind {
    Cells(value) => captured_result_borrow_available(value)
    Resident(value) => captured_resident_result_borrow_available(value)
    Source(value) =>
      value.live &&
      @query.captured_source_matches_result(value.source, value.occurrence)
  }
}

///|
/// Read only this original consumer's explicit retention state. In particular,
/// do not call the installed material's availability callback at a final fence.
fn captured_any_result_borrow_retained(
  borrow : CapturedAnyResultBorrow,
) -> Bool {
  match borrow.kind {
    Cells(value) => value.pin.live
    Resident(value) => value.pin.live
    Source(value) => value.live
  }
}

///|
/// A live Result pin belongs to one exact captured Run, independently of CIDs.
pub fn captured_any_result_borrow_matches_run(
  borrow : CapturedAnyResultBorrow,
  run : CapturedDAG,
) -> Bool {
  let matches = match borrow.kind {
    Cells(value) => physical_equal(value.pin.run, run)
    Resident(value) => physical_equal(value.pin.run, run)
    Source(value) => physical_equal(value.run, run)
  }
  matches && captured_any_result_borrow_available(borrow)
}

///|
/// Equal rows or semantic identities do not transfer custody. Compare the
/// live Run, producer task and checked Result port without reading payloads.
pub fn captured_any_result_borrows_share_view(
  first : CapturedAnyResultBorrow,
  second : CapturedAnyResultBorrow,
) -> Bool {
  if !captured_any_result_borrow_available(first) ||
    !captured_any_result_borrow_available(second) {
    return false
  }
  let same_producer = match (first.kind, second.kind) {
    (Cells(a), Cells(b)) =>
      physical_equal(a.pin.run, b.pin.run) &&
      a.pin.task == b.pin.task &&
      physical_equal(a.pin.output, b.pin.output)
    (Resident(a), Resident(b)) =>
      physical_equal(a.pin.run, b.pin.run) && a.pin.task == b.pin.task
    (Source(a), Source(b)) =>
      physical_equal(a.run, b.run) &&
      a.task == b.task &&
      physical_equal(a.source, b.source)
    _ => false
  }
  let a = captured_any_result_borrow_occurrence(first)
  let b = captured_any_result_borrow_occurrence(second)
  same_producer &&
  @execution.managed_result_occurrence_name(a) ==
  @execution.managed_result_occurrence_name(b) &&
  physical_equal(
    @execution.managed_result_occurrence_owner(a),
    @execution.managed_result_occurrence_owner(b),
  ) &&
  physical_equal(
    @execution.managed_result_occurrence_port(a),
    @execution.managed_result_occurrence_port(b),
  )
}

///|
/// Select the existing physical exporter from this original borrow's retained
/// representation. This immutable projection does not check or grant liveness;
/// the selected exporter still validates the original pin, owner and current.
pub fn captured_any_result_borrow_requires_managed_export(
  borrow : CapturedAnyResultBorrow,
) -> Bool {
  match borrow.kind {
    Resident(_) => true
    Cells(_) | Source(_) => false
  }
}

///|
pub fn captured_any_result_borrow_cell_output(
  borrow : CapturedAnyResultBorrow,
) -> @execution.CompletedOutput? {
  match borrow.kind {
    Cells(value) if captured_result_borrow_available(value) =>
      Some(captured_result_borrow_output(value))
    _ => None
  }
}

///|
/// Borrow the completion used to prove a checked Result input. The acquired
/// Source path must match the receipt to its own pinned producer, and the
/// export still carries that pin and the original acquisition's liveness.
pub fn captured_any_result_borrow_export_original_output(
  borrow : CapturedAnyResultBorrow,
  receipt : @execution.CompletedRelationExportReceipt,
) -> @execution.CompletedOutput? {
  match borrow.kind {
    Cells(_) => captured_any_result_borrow_cell_output(borrow)
    Resident(_) => @execution.completed_relation_export_original_source(receipt)
    Source(value) => {
      guard value.live &&
        @query.captured_source_result_export_has_original(value.source, receipt) &&
        @execution.completed_relation_export_original_source(receipt)
        is Some(output) &&
        // Receipt availability can return through the Source owner.
        value.live else {
        return None
      }
      Some(output)
    }
  }
}

///|
/// Inventory of this exact pinned producer. Unknown or unavailable material
/// remains absent; this never runs a count query or reads a second row stream.
pub fn captured_any_result_borrow_row_count(
  borrow : CapturedAnyResultBorrow,
) -> Int32? {
  match borrow.kind {
    Cells(value) if value.pin.live =>
      if @execution.completed_output_available(value.pin.output) {
        Some(@execution.completed_row_count(value.pin.output))
      } else {
        None
      }
    Resident(value) if value.pin.live =>
      match value.pin.reference {
        Managed(reference) =>
          @execution.managed_completed_reference_row_count(reference)
        Carrier(_) => None
      }
    Source(value) if value.live =>
      @query.captured_source_row_count(value.source)
    _ => None
  }
}

///|
pub fn[T] captured_any_result_borrow_matches_managed(
  borrow : CapturedAnyResultBorrow,
  output : @execution.ManagedCompletedOutput[T],
) -> Bool {
  match borrow.kind {
    Resident(value) =>
      captured_resident_result_borrow_matches_managed(value, output)
    Cells(_) | Source(_) => false
  }
}

///|
pub fn captured_any_result_borrow_matches_carrier(
  borrow : CapturedAnyResultBorrow,
  output : @execution.CarrierManagedCompletedOutput,
) -> Bool {
  match borrow.kind {
    Resident(value) =>
      captured_resident_result_borrow_matches_carrier(value, output)
    Cells(_) | Source(_) => false
  }
}

///|
pub fn release_captured_any_result_borrow(
  borrow : CapturedAnyResultBorrow,
) -> Bool {
  match borrow.kind {
    Cells(value) => release_captured_result_borrow(value)
    Resident(value) => release_captured_resident_result_borrow(value)
    Source(value) => {
      if !value.live || value.run.effect_pin_admission is Some(_) {
        return false
      }
      value.live = false
      value.run.lifetimes[value.task].pins -= 1
      collect_captured_retention(value.run)
      true
    }
  }
}

///|
/// One bounded Result export entry for cell and acquired representations.
/// Resident providers still supply their exact physical bridge separately.
pub fn start_captured_any_result_borrow_export(
  value : CapturedAnyResultBorrow,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
  converted_output? : @execution.CompletedOutput,
) -> Result[
  @execution.CompletedResultRelationExportPreparation,
  @execution.CompletedExportIssue,
] {
  if converted_output is Some(converted) {
    guard value.kind is Cells(borrow) &&
      captured_result_borrow_available(borrow) &&
      @execution.completed_output_same_occurrence(
        captured_result_borrow_output(borrow),
        converted,
      ) else {
      return Err(ForeignMaterial)
    }
    // A physical reader keeps the existing completion occurrence. Revoking
    // this exact pin also revokes every subsequent advance of its export.
    return @execution.start_completed_result_relation_export(
      @execution.restrict_completed_output(converted, () => {
        captured_any_result_borrow_available(value)
      }),
      captured_any_result_borrow_occurrence(value),
      result_view,
      max_rows,
      values,
      payload_wire,
      logical_wire,
      schema_limits,
      max_batch_bytes,
    )
  }
  match value.kind {
    Cells(borrow) =>
      start_captured_result_borrow_export(
        borrow, result_view, max_rows, values, payload_wire, logical_wire, schema_limits,
        max_batch_bytes,
      )
    Source(borrow) =>
      @query.start_captured_source_result_export(
        @query.restrict_captured_source(borrow.source, fn() { borrow.live }),
        borrow.occurrence,
        result_view,
        max_rows,
        values,
        payload_wire,
        logical_wire,
        schema_limits,
        max_batch_bytes,
      )
    Resident(_) => Err(NotCellRepresentation)
  }
}

///|
/// Acquire every exact Result before an operation starts. One later failure
/// releases all earlier pins, even if multiple members share one producer.
pub fn pin_captured_any_result_output_set(
  run : CapturedDAG,
  sources : Array[(Int32, @execution.ManagedResultOccurrence)],
  max_pins : Int32,
) -> Result[CapturedAnyResultOutputSet, RunIssue] {
  pin_captured_any_result_output_set_in_admission(run, sources, max_pins, None)
}

///|
fn pin_captured_any_result_output_set_in_admission(
  run : CapturedDAG,
  sources : Array[(Int32, @execution.ManagedResultOccurrence)],
  max_pins : Int32,
  admission : CapturedEffectPinAdmission?,
) -> Result[CapturedAnyResultOutputSet, RunIssue] {
  let borrows : Array[CapturedAnyResultBorrow] = []
  for (task, occurrence) in sources {
    match
      borrow_captured_any_result_output_in_admission(
        run, task, occurrence, max_pins, admission,
      ) {
      Ok(borrow) => borrows.push(borrow)
      Err(issue) => {
        if admission is None {
          for borrow in borrows {
            release_captured_any_result_borrow(borrow) |> ignore
          }
        }
        return Err(issue)
      }
    }
  }
  Ok({ borrows, live: true, })
}

///|
pub fn captured_any_result_output_set_borrow_at(
  set : CapturedAnyResultOutputSet,
  index : Int32,
) -> CapturedAnyResultBorrow? {
  if set.live {
    set.borrows.get(index)
  } else {
    None
  }
}

///|
pub fn release_captured_any_result_output_set(
  set : CapturedAnyResultOutputSet,
) -> Bool {
  if !set.live {
    return false
  }
  if set.borrows.get(0) is Some(first) {
    let run = match first.kind {
      Cells(value) => value.pin.run
      Resident(value) => value.pin.run
      Source(value) => value.run
    }
    if run.effect_pin_admission is Some(_) {
      return false
    }
  }
  set.live = false
  for borrow in set.borrows {
    release_captured_any_result_borrow(borrow) |> ignore
  }
  true
}

///|
/// Share the checked Result projection and order without creating another
/// serializer or copying its rows. The borrow must stay live through export.
pub fn start_captured_result_borrow_export(
  borrow : CapturedResultBorrow,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[
  @execution.CompletedResultRelationExportPreparation,
  @execution.CompletedExportIssue,
] {
  @execution.start_completed_result_relation_export(
    captured_result_borrow_output(borrow),
    borrow.occurrence,
    result_view,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_batch_bytes,
  )
}

///|
priv struct TaskRetention {
  mut holding : @resources.Holding?
  mut release_confirmed : () -> Bool
  parents : Array[Int32]
  mut cleanup_observation : CleanupObservation
}

///|
fn task_parents(run : CapturedDAG, task : Int32) -> Array[Int32] {
  let parents = []
  for edge in run.graph.data_iter() {
    if edge.consumer == task && !parents.contains(edge.producer) {
      parents.push(edge.producer)
    }
  }
  parents
}

///|
/// Trusted Host accounting: associate its exact allocation token only after this
/// task has established success. Task zero is the validated captured root.
/// Sharing is by owned token, never equal CIDs. The Host must keep this port
/// open while exporting the allocation to users outside this run.
/// External storage supplies its original physical-release predicate here;
/// logical close and lack of consumers do not establish physical cleanup.
/// The default is for allocations requiring no asynchronous external release.
pub fn retain_captured_task_allocation(
  run : CapturedDAG,
  task : Int32,
  holding : @resources.Holding,
  release_confirmed~ : () -> Bool = fn() { true },
) -> Result[Unit, @resources.LedgerIssue] {
  if !@resources.holding_belongs_to(run.ledger, holding) {
    return Err(ForeignOwner)
  }
  guard @resources.holding_available(run.ledger, holding) &&
    run.resources.get(task).bind(x => x) is Some(resource) &&
    resource.holding is None &&
    run.lifetimes[task].live else {
    return Err(InvalidCharge)
  }
  for existing in run.resources {
    if existing is Some(existing) &&
      existing.holding is Some(value) &&
      physical_equal(value, holding) {
      return Err(InvalidCharge)
    }
  }
  resource.holding = Some(holding)
  resource.release_confirmed = release_confirmed
  Ok(())
}

///|
// A borrowed current observation of the SAME allocation transferred by Row.
// It issues neither a holding nor cleanup permission.
pub fn captured_task_allocation_matches(
  run : CapturedDAG,
  task : Int32,
  holding : @resources.Holding,
) -> Bool {
  captured_task_original_allocation(run, task) is Some(original) &&
  physical_equal(original, holding)
}

///|
fn captured_task_original_allocation(
  run : CapturedDAG,
  task : Int32,
) -> @resources.Holding? {
  run.resources
  .get(task)
  .bind(value => value)
  .bind(resource => resource.holding)
  .filter(holding => @resources.holding_available(run.ledger, holding))
}

///|
/// Lend the transferred allocation identity while its original Source port
/// is live. The DAG still owns physical cleanup and returns the allocation.
pub fn borrow_captured_task_source_allocation(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
  reservation : @resources.Reservation,
) -> @resources.Holding? {
  guard captured_task_source_original_matches(run, task, source) &&
    captured_task_original_allocation(run, task) is Some(holding) &&
    @resources.captured_allocation_available(run.ledger, reservation, holding) else {
    return None
  }
  Some(holding)
}

///|
/// Poll the original attached physical-release checks after Host cleanup.
/// This does not close any result, acknowledge cleanup, or replace its check.
/// Already disposed executions retain their original reservation until their
/// installed scratch and retention facts arrive; observe those facts too.
pub fn refresh_captured_retention(run : CapturedDAG) -> Unit {
  refresh_captured_task_boundary_cleanup(run)
  collect_captured_retention(run)
  for execution in run.executions {
    if execution is Some(execution) && execution.disposed {
      release_task_execution(run, execution) |> ignore
    }
  }
}

///|
/// Retain an already completed materialized output before the Host closes its
/// ordinary port. The caller supplies a finite per-task pin ceiling; no cells
/// or rows are copied. Managed and Carrier outputs require a separate physical
/// retention owner and are rejected here.
fn pin_captured_task_completion_internal(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
  max_pins : Int32,
  require_cells : Bool,
  admission~ : CapturedEffectPinAdmission? = None,
) -> Result[CapturedOutputPin, RunIssue] {
  if max_pins <= 0 || task < 0 || task >= run.outputs.length() {
    return Err(ForeignCandidate)
  }
  if !task_done(run, task) ||
    captured_task_target(run, task) != Some(target) ||
    !run.lifetimes[task].live {
    return Err(NotReady)
  }
  guard run.outputs[task] is Some(Materialized(output)) else {
    return Err(UnsupportedGraph)
  }
  if require_cells && !@execution.completed_has_cell_access(output) {
    return Err(UnsupportedGraph)
  }
  if !@execution.completed_output_available(output) {
    return Err(NotReady)
  }
  match acquire_captured_task_pin(run, task, max_pins, admission) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  Ok({ run, task, output, live: true, })
}

///|
/// The ordinary task borrow requires cell access. Retained representations
/// must be converted through an exact checked Result completion borrow.
pub fn pin_captured_task_output(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
  max_pins : Int32,
) -> Result[CapturedOutputPin, RunIssue] {
  pin_captured_task_completion_internal(run, task, target, max_pins, true)
}

///|
/// Read a materialized Relation through this exact live pin. The returned
/// alias is revoked when the pin is released, even if the caller retains it.
/// A loss of the original completion remains observable independently.
pub fn captured_output_pin_materialized(
  pin : CapturedOutputPin,
) -> @execution.CompletedOutput {
  @execution.restrict_completed_output(pin.output, fn() { pin.live })
}

///|
/// End one consumer's custody exactly once. The original physical-release
/// predicate still decides when its allocation may leave the ledger.
pub fn release_captured_output_pin(pin : CapturedOutputPin) -> Bool {
  if !drop_captured_output_pin(pin) {
    return false
  }
  collect_captured_retention(pin.run)
  true
}

///|
fn drop_captured_output_pin(pin : CapturedOutputPin) -> Bool {
  if !pin.live || pin.run.effect_pin_admission is Some(_) {
    return false
  }
  pin.live = false
  pin.run.lifetimes[pin.task].pins -= 1
  true
}

///|
/// Acquire every exact checked Result occurrence before a multi-consumer
/// operation starts. Failure releases earlier pins, including repeated
/// occurrences of the same task, without closing the producer's own port.
pub fn pin_captured_result_output_set(
  run : CapturedDAG,
  sources : Array[(Int32, @execution.ManagedResultOccurrence)],
  max_pins : Int32,
) -> Result[CapturedResultOutputSet, RunIssue] {
  let borrows : Array[CapturedResultBorrow] = []
  for (task, occurrence) in sources {
    match borrow_captured_result_output(run, task, occurrence, max_pins) {
      Ok(borrow) => borrows.push(borrow)
      Err(issue) => {
        for borrow in borrows {
          release_captured_result_borrow(borrow) |> ignore
        }
        return Err(issue)
      }
    }
  }
  Ok({ borrows, live: true, })
}

///|
pub fn captured_result_output_set_borrow_at(
  set : CapturedResultOutputSet,
  index : Int32,
) -> CapturedResultBorrow? {
  if set.live {
    set.borrows.get(index)
  } else {
    None
  }
}

///|
pub fn captured_result_output_set_pin_at(
  set : CapturedResultOutputSet,
  index : Int32,
) -> CapturedOutputPin? {
  if set.live {
    set.borrows.get(index).map(borrow => borrow.pin)
  } else {
    None
  }
}

///|
pub fn release_captured_result_output_set(
  set : CapturedResultOutputSet,
) -> Bool {
  if !set.live ||
    (
      set.borrows.get(0) is Some(first) &&
      first.pin.run.effect_pin_admission is Some(_)
    ) {
    return false
  }
  set.live = false
  for borrow in set.borrows {
    release_captured_result_borrow(borrow) |> ignore
  }
  true
}

///|
/// Release the Host's result port. Already completed descendants keep their own
/// results and the backing allocations they retain; new readers are revoked.
/// Exporting a result outside this run requires the Host to keep its port open
/// for that external use. This is not a GC/foreign-handle discovery mechanism.
pub fn close_captured_task_output(run : CapturedDAG, task : Int32) -> Unit {
  if task < 0 || task >= run.outputs.length() {
    return
  }
  if !task_done(run, task) {
    return
  }
  if run.executions[task] is Some(execution) && !execution.disposed {
    close_task_execution(run, execution)
    return
  }
  run.lifetimes[task].live = false
  run.sources[task] = None
  run.original_sources[task] = None
  // A pinned consumer owns a separate alias until its release. The ordinary
  // port is revoked immediately; its output slot may be dropped now.
  run.outputs[task] = None
  // A cached binding is not a started consumer. Drop our revoked aliases;
  // an in-flight native attempt keeps its input until cleanup is confirmed.
  for edge in run.graph.data_iter() {
    if edge.producer == task &&
      !run.done[edge.consumer] &&
      !(run.running is Some((active, _)) && active == edge.consumer) {
      clear_captured_inputs(run, edge.consumer)
    }
  }
  collect_captured_retention(run)
}

///|
/// An owner may reclaim a closed task's backing only after the task and all
/// of its accounted consumers release their original borrows.
pub fn captured_task_backing_reclaimable(
  run : CapturedDAG,
  task : Int32,
) -> Bool {
  run.stopped &&
  task >= 0 &&
  task < run.resources.length() &&
  run.resources[task] is None &&
  !captured_task_retention_borrowed(run, task)
}

///|
/// Observe only the stopped graph's original children. Capacity held by
/// another owner on the same Run Ledger has its own cleanup boundary.
pub fn captured_dag_cleanup_complete(run : CapturedDAG) -> Bool {
  run.stopped &&
  run.running is None &&
  !captured_task_boundary_cleanup_pending(run) &&
  run.executions.all(execution => execution is None) &&
  run.resources.all(resource => resource is None) &&
  run.sources.all(source => source is None) &&
  run.outputs.all(output => output is None) &&
  run.lifetimes.all(lifetime => lifetime.pins == 0) &&
  run.resident_environments.all(environment => environment.settled)
}

///|
fn collect_captured_retention(run : CapturedDAG) -> Unit {
  // Keep reverse dependency order; an independently refused sibling must not
  // prevent other eligible children from releasing their own originals.
  for task = run.resources.length() - 1; task >= 0; task = task - 1 {
    release_captured_task_retention(run, task) |> ignore
  }
}

///|
fn release_captured_task_retention(
  run : CapturedDAG,
  task : Int32,
) -> Result[Bool, @resources.LedgerIssue] {
  guard !run.lifetimes[task].live &&
    run.lifetimes[task].pins == 0 &&
    run.resources[task] is Some(resource) else {
    return Ok(true)
  }
  let previous = resource.cleanup_observation
  match previous {
    CleanupChecking => return Ok(false)
    CleanupReady | CleanupRefused(_) => ()
  }
  resource.cleanup_observation = CleanupChecking
  let observed = release_captured_task_retention_owned(run, task, resource)
  // Preserve the last accounting refusal until this original actually retires;
  // a later physical-pending observation does not erase that diagnosis.
  let result = match (observed, previous) {
    (Ok(false), CleanupRefused(issue)) => Err(issue)
    _ => observed
  }
  resource.cleanup_observation = match result {
    Err(issue) => CleanupRefused(issue)
    Ok(true) => CleanupReady
    Ok(false) => previous
  }
  result
}

///|
fn release_captured_task_retention_owned(
  run : CapturedDAG,
  task : Int32,
  resource : TaskRetention,
) -> Result[Bool, @resources.LedgerIssue] {
  if run.executions[task] is Some(execution) &&
    (!execution.disposed || !task_execution_retention_released(execution)) {
    return Ok(false)
  }
  if captured_task_retention_borrowed(run, task) {
    return Ok(true)
  }
  if !(resource.release_confirmed)() {
    return Ok(false)
  }
  // Recheck actual borrows after the external physical-release observation.
  // A successful predicate cannot revoke a pin acquired by its own reentry.
  if captured_task_retention_borrowed(run, task) {
    return Ok(true)
  }
  // Predicates and Common currentness may reenter. Do not clear another slot.
  guard run.resources[task] is Some(current) &&
    physical_equal(current, resource) else {
    return Ok(true)
  }
  if resource.holding is Some(holding) {
    match @resources.release_allocation(run.ledger, holding) {
      Err(issue) => return Err(issue)
      Ok(_) => resource.holding = None
    }
  }
  if run.resources[task] is Some(current) && physical_equal(current, resource) {
    run.resources[task] = None
  }
  Ok(true)
}

///|
fn captured_task_retention_borrowed(run : CapturedDAG, task : Int32) -> Bool {
  run.lifetimes[task].live || captured_task_has_retention_borrowers(run, task)
}

///|
fn captured_task_has_retention_borrowers(
  run : CapturedDAG,
  task : Int32,
) -> Bool {
  if run.lifetimes[task].pins != 0 {
    return true
  }
  for child in run.resources {
    if child is Some(child) && child.parents.contains(task) {
      return true
    }
  }
  run.running is Some((active, _)) &&
  run.graph
  .data_iter()
  .any(edge => edge.consumer == active && edge.producer == task)
}

///|
/// Invoke only after the original Host confirms stopped/cleaned native work.
fn captured_cleanup_confirmed(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Unit {
  if run.stopped &&
    run.running is Some((_, expected)) &&
    physical_equal(expected, execution) {
    run.running = None
    collect_captured_retention(run)
  }
}

///|
/// Match the already retained Relation to the existing commit witness. No
/// loan, callback or Sample authority is issued. A consumer still needs its
/// original Debug admission and availability check before reading any cells.
pub fn captured_task_output_pin_matches_committed_relation(
  run : CapturedDAG,
  boundary : CapturedTaskBoundary,
  pin : CapturedOutputPin,
) -> Bool {
  captured_committed_relation_pin_current(run, boundary, pin) &&
  captured_control_boundary_available(run.graph, pin.task)
}

///|
fn captured_committed_relation_pin_current(
  run : CapturedDAG,
  boundary : CapturedTaskBoundary,
  pin : CapturedOutputPin,
) -> Bool {
  guard boundary.phase != Before &&
    pin.live &&
    physical_equal(pin.run, run) &&
    pin.task == boundary.task &&
    captured_task_boundary_current(run, boundary) &&
    run.outputs[pin.task] is Some(Materialized(output)) else {
    return false
  }
  physical_equal(output, pin.output) &&
  @execution.completed_has_cell_access(output)
}
