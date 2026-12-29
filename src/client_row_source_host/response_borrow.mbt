///|
/// Verify the original checked preparation before an installed provider's
/// pure preparer may supply it to the ordinary Host. Equal body/CID values
/// are not a substitute for the original requirement and declared view.
pub fn check_row_acquisition_original(
  value : RowAcquisition,
  declaration : RowDeclaration,
  requirement : @planning.QueryRequirement,
) -> Result[Unit, RowHostIssue] {
  if !physical_equal(value.configuration.requirement, requirement) {
    return Err(ForeignDeclaration)
  }
  let source_ref = @planning.query_requirement_source(requirement).0
  guard row_declaration_view(declaration, source_ref) is Some(view) &&
    physical_equal(value.preparation.view, view) else {
    return Err(ForeignDeclaration)
  }
  Ok(())
}

///|
/// One non-reissuable response-reader borrow of the existing accounted run.
/// This is not a Run, reservation, credential grant or cleanup acknowledgement.
pub struct RowRunResponseBorrow {
  priv run : RowRun
  priv selection : RowResponseSelection
  priv mut cleanup_state : RowResponseCleanupState
  priv mut streamed_transfer : (RowPageCharge, Int64)?
  priv mut streamed_bytes : Int64
  priv mut streamed_responses : Int32
  priv mut streamed_peak_body : Int32
  priv mut streamed_capacity : ((Int64, Int32, Int32) -> @execution.ExecutionCapacity?)?
}

///|
priv enum RowResponseCleanupState {
  Unbound
  Bound
  GrowingWorkspace
  RetiringWorkspace
  WorkspaceReturned
}

///|
pub enum RowResponseSelection {
  QueryResponse(RowAcquisition)
  InputResponse(RowInputAcquisition)
}

///|
/// Select the exact checked Query acquisition for subsequent response custody.
pub fn bind_query_response_original(
  acquisition : RowAcquisition,
  declaration : RowDeclaration,
  requirement : @planning.QueryRequirement,
) -> Result[RowResponseSelection, RowHostIssue] {
  check_row_acquisition_original(acquisition, declaration, requirement).map(_ => {
    QueryResponse(acquisition)
  })
}

///|
/// Select the exact checked Whole acquisition for subsequent response custody.
pub fn bind_input_response_original(
  acquisition : RowInputAcquisition,
  declaration : RowDeclaration,
  original : @sourcequery.SourceAcquisition,
) -> Result[RowResponseSelection, RowHostIssue] {
  check_row_input_acquisition_original(acquisition, declaration, original).map(_ => {
    InputResponse(acquisition)
  })
}

///|
pub fn borrow_row_run_responses(
  run : RowRun,
  acquisition : RowAcquisition,
) -> Result[RowRunResponseBorrow, RowHostIssue] {
  guard !run.closed &&
    !run.response_borrowed &&
    run.physical is Some(_) &&
    run.page_charge is None &&
    run.attempt.state is Reading(_) &&
    run.configuration is DirectConfiguration(configuration) else {
    return Err(InvalidState)
  }
  if !row_response_configuration_matches(
      configuration,
      acquisition.configuration,
    ) {
    return Err(ForeignDeclaration)
  }
  run.response_borrowed = true
  Ok({
    run,
    selection: QueryResponse(acquisition),
    cleanup_state: Unbound,
    streamed_transfer: None,
    streamed_bytes: 0L,
    streamed_responses: 0,
    streamed_peak_body: 0,
    streamed_capacity: None,
  })
}

///|
pub fn borrow_row_input_run_responses(
  run : RowRun,
  acquisition : RowInputAcquisition,
) -> Result[RowRunResponseBorrow, RowHostIssue] {
  guard !run.closed &&
    !run.response_borrowed &&
    run.physical is Some(_) &&
    run.page_charge is None &&
    run.attempt.state is Reading(_) &&
    run.configuration is InputConfiguration(original) &&
    physical_equal(original, acquisition) else {
    return Err(InvalidState)
  }
  run.response_borrowed = true
  Ok({
    run,
    selection: InputResponse(acquisition),
    cleanup_state: Unbound,
    streamed_transfer: None,
    streamed_bytes: 0L,
    streamed_responses: 0,
    streamed_peak_body: 0,
    streamed_capacity: None,
  })
}

///|
pub fn check_row_run_response_borrow_current(
  value : RowRunResponseBorrow,
) -> Result[Unit, RowHostIssue] {
  if value.cleanup_state is GrowingWorkspace ||
    value.cleanup_state is RetiringWorkspace {
    return Err(InvalidState)
  }
  let run = value.run
  let selected = match (run.configuration, value.selection) {
    (DirectConfiguration(original), QueryResponse(acquisition)) =>
      row_response_configuration_matches(original, acquisition.configuration)
    (InputConfiguration(original), InputResponse(acquisition)) =>
      physical_equal(original, acquisition)
    _ => false
  }
  guard !run.closed &&
    run.response_borrowed &&
    run.physical is Some(_) &&
    run.attempt.state is Reading(_) &&
    selected else {
    return Err(InvalidState)
  }
  Ok(())
}

///|
/// Borrow the SAME stored original selection after its one physical cleanup
/// observer is bound. This consumes nothing and creates no acquisition.
pub fn row_run_response_selection(
  value : RowRunResponseBorrow,
) -> Result[RowResponseSelection, RowHostIssue] {
  match check_row_run_response_borrow_current(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.cleanup_state is Bound else { return Err(InvalidState) }
  Ok(value.selection)
}

///|
/// Project the accounted Run and selection from their same bound response
/// borrow. This does not issue another borrow or retire the physical reader.
pub fn row_run_response_original(
  borrow : RowRunResponseBorrow,
) -> Result[(RowRun, RowResponseSelection), RowHostIssue] {
  row_run_response_selection(borrow).map(selection => (borrow.run, selection))
}

///|
/// The managed reader already charged the wire. Its provider codec may adopt
/// only that exact outstanding charge on the same current RowRun.
pub fn row_run_response_charge_current(
  borrow : RowRunResponseBorrow,
  charge : RowPageCharge,
) -> Bool {
  row_run_response_selection(borrow) is Ok(_) &&
  borrow.run.page_charge is Some(expected) &&
  physical_equal(expected, charge)
}

///|
/// Install this reader's original physical-stop observation before its I/O.
/// Logical abort/close keeps the same observer for cleanup; it does not require
/// a Reading state after the owner has already closed admission.
pub fn bind_row_run_response_borrow_cleanup(
  value : RowRunResponseBorrow,
  cleanup : () -> Bool,
) -> Result[Unit, RowHostIssue] {
  match check_row_run_response_borrow_current(value) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard value.cleanup_state is Unbound &&
    value.run.page_charge is None &&
    value.run.physical is Some(physical) &&
    physical.cleanup_confirmed is None else {
    return Err(InvalidState)
  }
  value.cleanup_state = Bound
  physical.cleanup_confirmed = Some(cleanup)
  Ok(())
}

///|
/// The actual charged response bounds its next native constructor. Grow the
/// SAME original reservation before decoding, retaining all previous native
/// outputs and failed children. Missing capacity or a copied borrow cannot
/// start another attempt or bypass the original reader's cleanup observer.
pub fn grow_row_run_response_capacity(
  value : RowRunResponseBorrow,
  capacity : @execution.ExecutionCapacity,
) -> Result[Unit, RowHostIssue] {
  grow_row_run_response_capacity_at_phase(value, capacity, ChargedPage)
}

///|
/// Reserve the SAME original reader's constructor backing before an announced
/// IPC body exists. An announcement is not a received page, transfer charge,
/// row, evidence or physical cleanup. Only the already-started, cleanup-bound
/// original provider borrow may enter; a live page ticket keeps its separate
/// charged-response entrance above.
pub fn grow_row_run_response_construction_capacity(
  value : RowRunResponseBorrow,
  capacity : @execution.ExecutionCapacity,
) -> Result[Unit, RowHostIssue] {
  grow_row_run_response_capacity_at_phase(value, capacity, BeforePage)
}

///|
priv enum RowResponseCapacityPhase {
  BeforePage
  ChargedPage
}

///|
fn grow_row_run_response_capacity_at_phase(
  value : RowRunResponseBorrow,
  capacity : @execution.ExecutionCapacity,
  phase : RowResponseCapacityPhase,
) -> Result[Unit, RowHostIssue] {
  match check_row_run_response_borrow_current(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.cleanup_state is Bound &&
    value.run.physical is Some(physical) &&
    physical.provider_capacity is Some(previous) else {
    return Err(InvalidState)
  }
  // Borrow the original Option; do not allocate another ticket/holder or
  // promote an untrusted announced length to received-byte evidence.
  let expected_charge = value.run.page_charge
  match (phase, expected_charge) {
    (BeforePage, None) => ()
    (ChargedPage, Some(charge)) if !charge.consumed => ()
    _ => return Err(InvalidState)
  }
  if @execution.execution_capacity_retained_bytes(capacity) <
    @execution.execution_capacity_retained_bytes(previous) ||
    @execution.execution_capacity_execution_bytes(capacity) <
    @execution.execution_capacity_execution_bytes(previous) {
    return Err(Physical(InvalidCharge))
  }
  // The reader reuses its SAME immutable peak quote for a smaller response.
  // With a live charge, keep the existing cheap original-state/ticket path.
  // An announcement has no received ticket: re-enter the original Resource
  // current fence even when the immutable capacity itself is unchanged.
  if phase is ChargedPage && physical_equal(capacity, previous) {
    return Ok(())
  }
  let (retained, execution) = match value.selection {
    QueryResponse(acquisition) =>
      match
        (if row_acquisition_is_listing(acquisition) {
          row_listing_capacity_sum(
            row_acquisition_retained_capacity(acquisition),
            row_acquisition_execution_capacity(acquisition),
            physical.execution_scratch,
            Some(capacity),
          )
        } else {
          row_provider_capacity_sum(
            row_acquisition_retained_capacity(acquisition),
            row_acquisition_execution_capacity(acquisition),
            physical.execution_scratch,
            Some(capacity),
          )
        }) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
    InputResponse(_) => {
      // The input already reserved its admitted row prefix on this same
      // ledger entry. Replace only the provider component, keeping the
      // receiver's funded rows and decode workspace in the total.
      let (current_retained, current_execution) = match
        @resources.reservation_capacity_amounts(
          physical.ledger,
          physical.reservation,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Physical(issue))
      }
      let extra_retained = @execution.execution_capacity_retained_bytes(
          capacity,
        ) -
        @execution.execution_capacity_retained_bytes(previous)
      let extra_execution = @execution.execution_capacity_execution_bytes(
          capacity,
        ) -
        @execution.execution_capacity_execution_bytes(previous)
      guard @execution.checked_preparation_add_product(
          current_retained, extra_retained, 1L,
        )
        is Some(retained) &&
        @execution.checked_preparation_add_product(
          current_execution, extra_execution, 1L,
        )
        is Some(execution) else {
        return Err(Physical(InvalidLimits))
      }
      (retained, execution)
    }
  }
  // Resource current may synchronously close/reenter this RowRun. Fence the
  // original borrow before that callback and retain any successful new debit
  // even when its post-callback Row state is no longer usable.
  value.cleanup_state = GrowingWorkspace
  let result = grow_row_run_memory(
    physical.ledger,
    physical.reservation,
    retained,
    execution,
  )
  value.cleanup_state = Bound
  match result {
    Err(issue) => return Err(issue)
    Ok(_) => physical.provider_capacity = Some(capacity)
  }
  match (expected_charge, value.run.page_charge) {
    (None, None) => ()
    (Some(original), Some(current)) if physical_equal(original, current) &&
      !original.consumed => ()
    _ => return Err(InvalidState)
  }
  check_row_run_response_borrow_current(value)
}

///|
fn grow_row_run_memory(
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, RowHostIssue] {
  let refusal = Ref(None)
  @resources.grow_execution_reservation_capacity(
    ledger,
    reservation,
    retained,
    execution,
    refusal~,
  ).map_err(issue => {
    match refusal.val {
      Some(value) => PhysicalCapacity(value)
      None => Physical(issue)
    }
  })
}

///|
/// Drop only a completed physical reply constructor's workspace. The SAME
/// reader has returned from its original process close and keeps all measured
/// reply snapshots in capacity. Preserve every nonprovider receiver remainder,
/// current fence, original page ticket and physical cleanup duty unchanged.
pub fn complete_row_run_response_construction_capacity(
  value : RowRunResponseBorrow,
  capacity : @execution.ExecutionCapacity,
) -> Result[Unit, RowHostIssue] {
  // A completed direct Query keeps its admitted Values and original Row
  // backing. Its trusted physical implementation may return only retired
  // provider construction E through the SAME bound cleanup observer. Do not
  // reuse the Reading/page-ticket cut or reduce any retained holding here.
  if value.selection is QueryResponse(_) &&
    row_response_workspace_capture_current(value) {
    return retire_row_run_response_workspace_selected(value, Some(capacity))
  }
  match check_row_run_response_borrow_current(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard value.cleanup_state is Bound &&
    value.run.physical is Some(physical) &&
    physical.provider_capacity is Some(previous) else {
    return Err(InvalidState)
  }
  let expected_charge = value.run.page_charge
  if expected_charge is Some(charge) && charge.consumed {
    return Err(InvalidState)
  }
  let previous_r = @execution.execution_capacity_retained_bytes(previous)
  let previous_e = @execution.execution_capacity_execution_bytes(previous)
  let next_r = @execution.execution_capacity_retained_bytes(capacity)
  let next_e = @execution.execution_capacity_execution_bytes(capacity)
  let (retained, execution) = match
    @resources.reservation_capacity_amounts(
      physical.ledger,
      physical.reservation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if next_r > previous_r ||
    next_e > previous_e ||
    retained < previous_r ||
    execution < previous_e {
    return Err(Physical(InvalidCharge))
  }
  value.cleanup_state = GrowingWorkspace
  let result = @resources.reduce_execution_reservation_capacity(
    physical.ledger,
    physical.reservation,
    retained - previous_r + next_r,
    execution - previous_e + next_e,
  )
  value.cleanup_state = Bound
  match result {
    Err(issue) => return Err(Physical(issue))
    Ok(_) => physical.provider_capacity = Some(capacity)
  }
  // A successful return is monotonic even if its current callback cancelled.
  match (expected_charge, value.run.page_charge) {
    (None, None) => ()
    (Some(original), Some(current)) if physical_equal(original, current) &&
      !original.consumed => ()
    _ => return Err(InvalidState)
  }
  check_row_run_response_borrow_current(value)
}

///|
// Completed nonlisting captures keep their Source, evidence and original
// cleanup observer. Keyed and listing lifetimes do not use this cut.
fn row_response_workspace_capture_current(value : RowRunResponseBorrow) -> Bool {
  let run = value.run
  if run.closed || !run.response_borrowed {
    return false
  }
  match (value.selection, run.configuration, run.attempt.state) {
    (QueryResponse(acquisition), DirectConfiguration(configuration), Captured(_)
    ) =>
      row_response_configuration_matches(
        configuration,
        acquisition.configuration,
      ) &&
      !row_acquisition_is_listing(acquisition)
    (
      InputResponse(acquisition),
      InputConfiguration(original),
      InputCaptured(_)
      | OrderedInput(_, None)
      | InputAwaitingCleanup(_, _) as state,
    ) =>
      physical_equal(original, acquisition) &&
      acquisition.preparation.file_listing is None &&
      acquisition.preparation.listing_rows is None &&
      run.page_charge is None &&
      run.physical is Some(physical) &&
      run.input_progress is Some(progress) &&
      progress.preflight is None &&
      progress.parser is None &&
      (if state is InputAwaitingCleanup(_, _) {
        acquisition.preparation.projected_document &&
        progress.materialized_rows is Some(_)
      } else {
        // OrderedInput can also hold no receipt while finalizing. Its input
        // holding is installed only after the original receipt is sealed.
        physical.holding is Some(_)
      })
    _ => false
  }
}

///|
/// Return the selected provider's retired construction workspace after the
/// SAME bound reader confirms retirement. Whole-input pages have transferred
/// their immutable checked values to the separately charged input holding;
/// return only provider R/E and page E, keeping receiver R/E, that holding,
/// the original observer and all consumed history. Provider holder metadata
/// remains its caller's separate obligation. Query captures retain their old
/// frame remainder. A logical stop or a completed page alone is insufficient.
pub fn retire_row_run_response_workspace(
  value : RowRunResponseBorrow,
) -> Result[Unit, RowHostIssue] {
  retire_row_run_response_workspace_selected(value, None)
}

///|
// A selected completed-Query remainder comes from the SAME physical
// implementation's admitted constructor/projection recipe, never a Program
// allowance. Preserve the complete nonprovider Row frame and every R/holding
// obligation. The default path retains its existing provider-R remainder.
fn retire_row_run_response_workspace_selected(
  value : RowRunResponseBorrow,
  provider_remainder : @execution.ExecutionCapacity?,
) -> Result[Unit, RowHostIssue] {
  guard row_response_workspace_capture_current(value) else {
    return Err(InvalidState)
  }
  if value.cleanup_state is WorkspaceReturned && provider_remainder is None {
    return Ok(())
  }
  guard (
      value.cleanup_state is Bound || value.cleanup_state is WorkspaceReturned
    ) &&
    value.run.physical is Some(physical) &&
    physical.provider_capacity is Some(provider) &&
    physical.cleanup_confirmed is Some(confirm) else {
    return Err(InvalidState)
  }
  let projected_input_return = row_run_projected_document(value.run) &&
    value.run.attempt.state is InputAwaitingCleanup(_, _)
  let (remaining_retention, remaining) = match value.selection {
    QueryResponse(acquisition) if value.run.input_progress is Some(progress) &&
      progress.materialized_rows is Some((rows, _)) => {
      // Only the admitted prefix and its borrowed text survive parser retirement.
      guard provider_remainder is None &&
        value.run.attempt.state is Captured(observation) &&
        row_capture_holding_bytes(observation) is Some(held) &&
        physical.holding is Some(_) &&
        value.run.page_charge is None &&
        progress.parser is None else {
        return Err(InvalidState)
      }
      guard @execution.checked_preparation_add_product(
          rows,
          progress.projected_backing_bytes,
          1L,
        )
        is Some(bytes) else {
        return Err(Physical(InvalidLimits))
      }
      match
        row_provider_capacity_sum(
          row_acquisition_retained_capacity(acquisition),
          row_acquisition_execution_capacity(acquisition),
          physical.execution_scratch,
          @execution.execution_capacity(bytes, bytes),
        ) {
        Ok((retained, execution)) if retained >= held =>
          (Some(retained - held), execution)
        Ok(_) => return Err(Physical(InvalidCharge))
        Err(issue) => return Err(issue)
      }
    }
    QueryResponse(acquisition) => {
      // Preserve the direct capture's original retained-frame remainder.
      let provider_retained = @execution.execution_capacity_retained_bytes(
        provider,
      )
      let provider_execution = match provider_remainder {
        None => provider_retained
        Some(remaining) => {
          guard physical.holding is Some(_) && value.run.page_charge is None else {
            return Err(InvalidState)
          }
          let retained = @execution.execution_capacity_retained_bytes(remaining)
          let execution = @execution.execution_capacity_execution_bytes(
            remaining,
          )
          if retained > provider_retained ||
            execution > @execution.execution_capacity_execution_bytes(provider) {
            return Err(Physical(InvalidCharge))
          }
          execution
        }
      }
      let base = row_acquisition_execution_capacity(acquisition)
      if provider_execution > 9223372036854775807L - base ||
        physical.execution_scratch >
        9223372036854775807L - base - provider_execution {
        return Err(Physical(InvalidLimits))
      }
      (None, base + provider_execution + physical.execution_scratch)
    }
    InputResponse(_) => {
      if provider_remainder is Some(_) {
        return Err(InvalidState)
      }
      // The SAME token funded provider construction beside the receiver.
      // Its immutable transferred values now have their own input holding;
      // no provider document/cursor is stored in the receiver's Value graph.
      // Keep every receiver remainder, rather than settling the whole token.
      if projected_input_return {
        // The syntax, transient keys and typed construction have returned.
        // The receiver's measured row prefix remains on this same token
        // while the existing key/identity validation prepares its cursor.
        guard row_input_capture_retained(value.run) is Some(retained) &&
          @execution.checked_preparation_add_product(
            retained,
            physical.execution_scratch,
            1L,
          )
          is Some(execution) else {
          return Err(Physical(InvalidLimits))
        }
        (Some(retained), execution)
      } else {
        let (retention, execution) = match
          @resources.reservation_capacity_amounts(
            physical.ledger,
            physical.reservation,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Physical(issue))
        }
        let provider_retained = @execution.execution_capacity_retained_bytes(
          provider,
        )
        let provider_execution = @execution.execution_capacity_execution_bytes(
          provider,
        )
        if retention < provider_retained ||
          execution < provider_execution ||
          execution - provider_execution < physical.execution_scratch {
          return Err(Physical(InvalidLimits))
        }
        (
          Some(retention - provider_retained),
          execution - provider_execution - physical.execution_scratch,
        )
      }
    }
  }
  if value.cleanup_state is WorkspaceReturned {
    return match
      @resources.reservation_capacity_amounts(
        physical.ledger,
        physical.reservation,
      ) {
      Ok((_, execution)) if execution == remaining => Ok(())
      Ok(_) => Err(Physical(InvalidCharge))
      Err(issue) => Err(Physical(issue))
    }
  }
  // Synchronous external observers may reenter. A throwing observer leaves
  // this cut fenced, while the unchanged final Row cleanup remains usable.
  value.cleanup_state = RetiringWorkspace
  if value.selection is InputResponse(_) &&
    (
      !input_row_capture_live(value.run) ||
      !row_response_workspace_capture_current(value)
    ) {
    value.cleanup_state = Bound
    return Err(Evidence(UnverifiedTransport))
  }
  let retired = confirm()
  if !row_response_workspace_capture_current(value) || !retired {
    value.cleanup_state = Bound
    return Err(Evidence(UnverifiedTransport))
  }
  let returned = match remaining_retention {
    None =>
      @resources.reduce_execution_reservation(
        physical.ledger,
        physical.reservation,
        remaining,
      )
    Some(retention) =>
      @resources.reduce_execution_reservation_capacity(
        physical.ledger,
        physical.reservation,
        retention,
        remaining,
      )
  }
  match returned {
    Err(issue) => {
      value.cleanup_state = Bound
      Err(Physical(issue))
    }
    Ok(_) => {
      // The original resource current callback may have closed the Source.
      // Returned retired workspace is monotonic: never restore an old amount
      // or clear the original cleanup observer after that callback.
      value.cleanup_state = WorkspaceReturned
      if projected_input_return {
        physical.provider_capacity = None
      }
      if row_response_workspace_capture_current(value) {
        Ok(())
      } else {
        Err(InvalidState)
      }
    }
  }
}

///|
// Only the actual reserved listing constructor retains this original. A
// foreign/equal configuration, report wire or cursor cannot substitute it.
fn row_response_configuration_matches(
  actual : RowHostConfiguration,
  original : RowHostConfiguration,
) -> Bool {
  physical_equal(actual, original) ||
  (
    actual.listing_rows is Some(ReportListingRows(_, reports)) &&
    reports.original_configuration is Some(retained) &&
    physical_equal(retained, original)
  )
}
