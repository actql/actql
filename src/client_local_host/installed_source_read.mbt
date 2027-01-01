///|
/// One Source occurrence of an admitted Run. The Run retains its Ledger and
/// the physical installation retains the original child through cleanup.
struct ClientInstalledSourceRead {
  mut original : ClientInstalledSourceRead?
  mut managed_run : (ClientInstalledManagedRun, Int32)?
  mut ledger : @resources.Ledger?
  mut owner : ClientLocalSequenceOwner?
  mut declaration : @row_source_host.RowDeclaration?
  mut requirement : @planning.QueryRequirement?
  mut acquisition : @row_source_host.RowAcquisition?
  mut whole_input : ClientInstalledWholeSourceCapacity?
  mut run : @row_source_host.RowRun?
  mut capture : ClientInstalledPendingCapture?
  mut order_residual : InstalledSourceOrderResidual?
  mut start : InstalledSourceReadStart
}

///|
priv struct InstalledSourceOrderResidual {
  steps : ArrayView[@environment.SourcePushdownStepDecision]
  stopped_by : InstalledSourceOrderStop
}

///|
pub(all) enum InstalledSourceOrderStop {
  ResidualReason(@environment.PushdownResidualReason)
  OrderedCompanionCapacity(@row_source_host.RowHostIssue)
}

///|
/// Return the same binder residual for every installed Whole reader.
pub fn installed_whole_order_stopping_reason(
  decision : @graph.SourceDecision,
) -> InstalledSourceOrderStop? {
  let steps = decision.pushdown_steps()
  guard steps.any(step => step.operation is OrderBy || step.operation is Limit) else {
    return None
  }
  Some(
    ResidualReason(
      match decision.stopped_by {
        Residual(reason) => reason
        _ => ImplementationUnavailable
      },
    ),
  )
}

///|
/// The recorded cause determines the residual plan for this Read. Capacity
/// that also applies to Whole input cannot become a residual plan.
fn installed_source_order_residual_steps(
  residual : InstalledSourceOrderResidual,
) -> ArrayView[@environment.SourcePushdownStepDecision]? {
  let reason = match residual.stopped_by {
    ResidualReason(reason) => reason
    OrderedCompanionCapacity(issue) if issue.is_memory_limit() =>
      ImplementationUnavailable
    OrderedCompanionCapacity(_) => return None
  }
  let mut earlier = false
  let selected = []
  for step in residual.steps {
    let decision : @environment.PushdownDecision = match step.decision {
      Exact => Residual(if earlier { EarlierResidual } else { reason })
      observed => observed
    }
    earlier = earlier || !(decision is Exact)
    selected.push({ ..step, decision, })
  }
  Some(selected[:])
}

///|
pub(all) enum ClientInstalledSourceReadIssue {
  ForeignOriginal
  AlreadyBound
  AlreadyStarted
  Unbound
  Retired
  CleanupPending
  Resource(@resources.LedgerIssue)
  Acquisition(@row_source_host.RowHostIssue)
  ManagedRun(ClientInstalledManagedRunIssue)
}

///|
fn require_installed_source_read_original(
  value : ClientInstalledSourceRead,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  if value.original is None && value.start is Started && value.ledger is None {
    return Err(Retired)
  }
  guard value.original is Some(original) && physical_equal(original, value) else {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
fn require_installed_source_read_current(
  value : ClientInstalledSourceRead,
) -> Result[@resources.Ledger, ClientInstalledSourceReadIssue] {
  match require_installed_source_read_original(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.ledger is Some(ledger) else { return Err(Retired) }
  guard value.managed_run is Some((run, occurrence)) else {
    return Err(Retired)
  }
  let original = match require_installed_managed_run(run) {
    Err(Ledger(issue)) => return Err(Resource(issue))
    Err(issue) => return Err(ManagedRun(issue))
    Ok(original) => original
  }
  guard physical_equal(original, ledger) &&
    run.reads.get(occurrence) is Some(Some(selected)) &&
    physical_equal(selected, value) else {
    return Err(ForeignOriginal)
  }
  // The current callback may retire this read but leave the parent's slot.
  // These scalar/reference guards add no Result/Unit constructor to existing
  // Source paths; preserve their original single returned Ledger Result.
  // Successful retirement cuts both aliases. Preserve its typed outcome
  // before checking nominal correspondence after the callback returns.
  guard value.ledger is Some(retained_ledger) else { return Err(Retired) }
  guard value.original is Some(retained) && physical_equal(retained, value) else {
    return Err(ForeignOriginal)
  }
  guard physical_equal(retained_ledger, ledger) &&
    value.managed_run is Some((retained_run, retained_occurrence)) &&
    physical_equal(retained_run, run) &&
    retained_occurrence == occurrence else {
    return Err(ForeignOriginal)
  }
  Ok(ledger)
}

///|
// No callback: fence the retained original after a current boundary, which may
// synchronously retire the read while leaving its parent's slot in place.
fn check_installed_source_read_retained_ledger(
  value : ClientInstalledSourceRead,
  ledger : @resources.Ledger,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  match require_installed_source_read_original(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.ledger is Some(original) else { return Err(Retired) }
  if !physical_equal(original, ledger) {
    return Err(ForeignOriginal)
  }
  guard value.managed_run is Some((run, occurrence)) else {
    return Err(Retired)
  }
  guard run.original is Some(original) &&
    physical_equal(original, run) &&
    run.ledger is Some(original_ledger) &&
    physical_equal(original_ledger, ledger) &&
    run.preparation is Some(_) &&
    run.reads.get(occurrence) is Some(Some(selected)) &&
    physical_equal(selected, value) else {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
/// Borrow the exact Whole decision after checking this original Read.
pub fn installed_whole_source_read_decision(
  read : ClientInstalledSourceRead,
) -> Result[@graph.SourceDecision, ClientInstalledSourceReadIssue] {
  require_installed_source_read_current(read).bind(_ => {
    guard read.managed_run is Some((run, slot)) &&
      read.whole_input is Some(input) else {
      return Err(ForeignOriginal)
    }
    let graph = match run.preparation {
      Some(PlannedEffectManaged(_, plan)) => Some(plan.graph)
      _ => run.captured_preparation.map(plan => plan.graph)
    }
    guard graph is Some(graph) &&
      graph.direct_source_decision(slot) is Ok(decision) &&
      decision.matches_whole_read(input.original) else {
      return Err(ForeignOriginal)
    }
    Ok(decision)
  })
}

///|
/// Currentness before any preparation work, without exposing the child Ledger.
pub fn check_installed_source_read_current(
  value : ClientInstalledSourceRead,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  require_installed_source_read_current(value).map(_ => ())
}

///|
/// The actual acquisition is created inside the earlier admitted preparation.
/// Keep all original references, rather than re-deriving a selector from CIDs.
pub fn attach_installed_source_read_acquisition(
  value : ClientInstalledSourceRead,
  declaration : @row_source_host.RowDeclaration,
  requirement : @planning.QueryRequirement,
  acquisition : @row_source_host.RowAcquisition,
  stage : Int32,
  source_index : Int32,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  match require_installed_source_read_current(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.owner is Some(owner) else { return Err(Unbound) }
  guard value.managed_run is Some((run, occurrence)) else {
    return Err(Retired)
  }
  match installed_managed_run_direct_occurrence(run, occurrence) {
    Some((selected_stage, selected_input, task)) =>
      if stage != selected_stage ||
        source_index != selected_input ||
        !(match run.preparation {
          Some(PlannedEffectManaged(_, plan)) =>
            plan.graph.is_capture_task(task)
          _ =>
            match run.captured_preparation {
              Some(plan) => plan.graph.is_capture_task(task)
              None => task == occurrence
            }
        }) {
        return Err(ForeignOriginal)
      }
    None => {
      let selected = match run.preparation {
        Some(PlannedEffectManaged(_, plan)) =>
          plan.direct_occurrences is Some(_)
        _ =>
          match run.captured_preparation {
            Some(plan) => plan.direct_occurrences is Some(_)
            None => false
          }
      }
      if selected || stage != occurrence || source_index != 0 {
        return Err(ForeignOriginal)
      }
    }
  }
  if run.captured_preparation is Some(plan) {
    guard installed_plan_query_capacity(plan, occurrence) is Some(original) &&
      original.acquisition is Some(expected) &&
      physical_equal(expected, acquisition) &&
      physical_equal(original.requirement, requirement) else {
      return Err(ForeignOriginal)
    }
  }
  let matches = match owner {
    Pure(prepared) =>
      @publication_host.client_query_requirement_matches_program(
        prepared, stage, source_index, requirement,
      )
    Effect(prepared) =>
      @publication_host.client_query_requirement_matches_effect_program(
        prepared, stage, source_index, requirement,
      )
  }
  if !matches {
    return Err(ForeignOriginal)
  }
  match
    @row_source_host.check_row_acquisition_original(
      acquisition, declaration, requirement,
    ) {
    Err(issue) => return Err(Acquisition(issue))
    Ok(_) => ()
  }
  if value.acquisition is Some(original) {
    if !physical_equal(original, acquisition) ||
      !(value.declaration is Some(selected) &&
      physical_equal(selected, declaration)) ||
      !(value.requirement is Some(selected) &&
      physical_equal(selected, requirement)) {
      return Err(AlreadyBound)
    }
    return Ok(())
  }
  value.declaration = Some(declaration)
  value.requirement = Some(requirement)
  value.acquisition = Some(acquisition)
  Ok(())
}

///|
fn claim_installed_source_read_start(
  value : ClientInstalledSourceRead,
  acquisition : @row_source_host.RowAcquisition,
) -> Result[@resources.Ledger, ClientInstalledSourceReadIssue] {
  let ledger = match require_installed_source_read_current(value) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard value.acquisition is Some(original) &&
    physical_equal(original, acquisition) else {
    return Err(ForeignOriginal)
  }
  if !(value.start is Unstarted) {
    return Err(AlreadyStarted)
  }
  value.start = Constructing
  Ok(ledger)
}

///|
fn retain_installed_source_read_run(
  value : ClientInstalledSourceRead,
  result : Result[@row_source_host.RowRun, @row_source_host.RowHostIssue],
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  match result {
    Err(issue) => {
      value.start = Started
      Err(Acquisition(issue))
    }
    Ok(run) => {
      // The same original keeps its actual returned child before the
      // construction latch opens for any subsequent retirement.
      value.run = Some(run)
      value.start = Started
      Ok(run)
    }
  }
}

///|
/// The existing provider capacity semantics, on the same original child only.
pub fn start_installed_source_read_provider_rows(
  value : ClientInstalledSourceRead,
  acquisition : @row_source_host.RowAcquisition,
  capacity : @execution.ExecutionCapacity?,
  nonce : String,
  original_stop : (@row_source_host.RowAttempt) -> Bool,
  transfer_bytes : Int64,
  execution_bytes : Int64,
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  let ledger = match claim_installed_source_read_start(value, acquisition) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  retain_installed_source_read_run(
    value,
    @row_source_host.start_accounted_provider_row_acquisition(
      acquisition, capacity, nonce, original_stop, ledger, transfer_bytes, execution_bytes,
    ),
  )
}

///|
/// Listing reports keep their existing supplementary reservation semantics.
pub fn start_installed_source_read_listing_rows(
  value : ClientInstalledSourceRead,
  acquisition : @row_source_host.RowAcquisition,
  capacity : @execution.ExecutionCapacity?,
  nonce : String,
  original_stop : (@row_source_host.RowAttempt) -> Bool,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  response_capacity~ : Bool = false,
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  let ledger = match claim_installed_source_read_start(value, acquisition) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  retain_installed_source_read_run(
    value,
    @row_source_host.start_accounted_listing_row_acquisition(
      acquisition,
      capacity,
      nonce,
      original_stop,
      ledger,
      transfer_bytes,
      execution_bytes,
      response_capacity~,
    ),
  )
}

///|
/// Cut only this consumer's managed references after the original RowRun says
/// its own capture/close duty is complete. The physical issuer still retains
/// the child for reporting and its distinct physical ACK; do not stop it here.
pub fn retire_installed_source_read(
  value : ClientInstalledSourceRead,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  // The consumed start state and absent original/Ledger are set only after
  // this opaque consumer's actual cleanup below. No new use is admitted.
  if value.original is None && value.start is Started && value.ledger is None {
    return Ok(())
  }
  match require_installed_source_read_original(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if value.start is Constructing {
    return Err(CleanupPending)
  }
  guard value.ledger is Some(ledger) else { return Ok(()) }
  if value.capture is Some(BorrowedInput(_, _, holding)) &&
    @resources.holding_available(ledger, holding) {
    return Err(CleanupPending)
  }
  if value.capture is Some(RestoredInput(original)) &&
    @resources.holding_available(ledger, original.holding) {
    return Err(CleanupPending)
  }
  if value.run is Some(run) {
    match @row_source_host.close_accounted_row_run(run) {
      Err(@row_source_host.InvalidState) => {
        ignore(@row_source_host.advance_row_capture_cleanup(run, 64))
        return Err(Acquisition(@row_source_host.InvalidState))
      }
      Err(issue) => return Err(Acquisition(issue))
      Ok(_) => ()
    }
    match @row_source_host.cleanup_row_capture(run) {
      Err(issue) => return Err(Acquisition(issue))
      Ok(false) => return Err(CleanupPending)
      Ok(true) => ()
    }
  }
  value.run = None
  value.capture = None
  value.order_residual = None
  value.acquisition = None
  value.whole_input = None
  value.requirement = None
  value.declaration = None
  value.owner = None
  value.ledger = None
  value.managed_run = None
  value.start = Started
  value.original = None
  Ok(())
}
