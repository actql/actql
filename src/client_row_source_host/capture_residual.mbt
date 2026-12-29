///|
/// This is custody of the existing Local guarded child, not a second executor.
/// The original attempt retains both its scan and child until cleanup succeeds.
priv struct RowCaptureResidual {
  receipt : @query.QueryReceipt
  execution : @local.GuardedRelationExecution
  workspace : @local.QueryResidualWorkspace
}

///|
fn RowCaptureResidual::failure(
  self : Self,
  issue : @connector.FixedComputeIssue,
) -> RowHostIssue {
  match self.workspace.refusal() {
    Some((_, Some(refusal))) => PhysicalCapacity(refusal)
    Some((failure, None)) => Physical(failure)
    None => Residual(issue)
  }
}

///|
fn row_capture_input_live(run : RowRun, receipt : @query.QueryReceipt) -> Bool {
  guard !run.closed &&
    run.issuer is DirectIssuer(issuer) &&
    run.attempt.state is AwaitingCleanup(scan) &&
    physical_equal(scan, @query.query_receipt_rows(receipt)) else {
    return false
  }
  @planning.query_evidence_registration_live(issuer.registration) &&
  @planning.query_evidence_transport_matches(issuer.registration, run.attempt)
}

///|
/// Prepare only the original checked acquisition prefix after physical stop.
/// No downstream JOIN, Model or Effect can execute through this handle.
pub fn begin_row_capture(run : RowRun) -> Result[Unit, RowHostIssue] {
  if run.configuration is InputConfiguration(_) {
    return begin_input_row_capture(run)
  }
  guard !run.closed &&
    run.residual is None &&
    run.configuration is DirectConfiguration(configuration) &&
    run.attempt.state is AwaitingCleanup(scan) else {
    return Err(InvalidState)
  }
  let query = @planning.query_material_owner(
    @planning.query_requirement_material(configuration.requirement),
  )
  let receipt = match @query.bind_query_receipt(query, scan) {
    Ok(value) => value
    Err(issue) => return Err(Attempt(Residual(@query.Execution(issue))))
  }
  if !row_capture_input_live(run, receipt) {
    return Err(Evidence(UnverifiedTransport))
  }
  let guards = @planning.query_requirement_guards(configuration.requirement)
  let configured = configuration.limits.guards
  let execution_limits = configuration.limits.execution
  guard run.physical is Some(owner) &&
    run.page_charge is None &&
    owner.holding is None else {
    return Err(InvalidState)
  }
  // AwaitingCleanup holds only the finished scan. Its original-input
  // parse/hash scratch is idle until export. No retained input, response
  // allocation or pending cleanup is released or lent to another attempt.
  let (original_retained, original_execution) = row_original_input_capacity()
  let workspace = @local.query_residual_workspace(
    owner.ledger,
    owner.reservation,
    original_execution - original_retained,
  )
  let execution_limits = if owner.provider_capacity is Some(_) {
    let entries = match
      fund_measured_query_workspace(
        run,
        receipt,
        execution_limits.rows.operation_entries,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    {
      ..execution_limits,
      rows: { ..execution_limits.rows, operation_entries: entries, },
    }
  } else {
    execution_limits
  }
  let execution = match
    @local.prepare_query_residual_execution(
      query,
      receipt,
      fn() { row_capture_input_live(run, receipt) },
      execution_limits,
      {
        max_work: configured.max_work,
        max_bytes: configured.max_bytes,
        max_nodes: configured.max_nodes,
        max_depth: configured.max_depth,
      },
      guards.max_rows,
      guards.max_value_bytes,
      max_name_bytes=configuration.limits.records.max_bytes,
      workspace~,
    ) {
    Ok(value) => value
    Err(Guard(issue)) => return Err(Residual(@connector.Guard(issue)))
    Err(Input(_)) => return Err(Residual(@connector.InputUnavailable))
    Err(Local(issue)) => return Err(Residual(issue))
  }
  run.residual = Some({ receipt, execution, workspace, })
  Ok(())
}

///|
fn row_query_key_workspace_entries(
  rows : Int32,
  key_width : Int32,
  original_entries : Int32,
) -> Int32? {
  if rows < 0 || key_width < 0 || original_entries < 0 {
    return None
  }
  if key_width == 0 {
    return Some(original_entries)
  }
  // The validator retains one key at a time. Each row keeps one map entry
  // and its key tuple; the checked schema contributes one slot per column.
  let width = key_width.to_int64()
  let entries = width + rows.to_int64() * (width + 1L)
  if entries > 2147483647L {
    return None
  }
  Some(Int32::max(original_entries, entries.to_int()))
}

///|
fn fund_measured_query_workspace(
  run : RowRun,
  receipt : @query.QueryReceipt,
  original_entries : Int32,
) -> Result[Int32, RowHostIssue] {
  guard run.physical is Some(physical) &&
    physical.provider_capacity is Some(_) &&
    physical.cleanup_confirmed is Some(_) else {
    return Err(InvalidState)
  }
  let rows = @query.query_receipt_rows(receipt)
  let count = @execution.captured_row_count(rows)
  // Validation and residual binding reuse this workspace. Binding holds a
  // logical root per admitted row beside the ordinary operation cursors.
  guard count <= 2147483647 - original_entries &&
    row_query_key_workspace_entries(
      count,
      @execution.captured_input_validation_key_width(rows),
      original_entries,
    )
    is Some(validation) else {
    return Err(Physical(InvalidLimits))
  }
  let entries = Int32::max(validation, original_entries + count)
  if entries == original_entries {
    return Ok(entries)
  }
  guard @execution.execution_capacity_inventory_add(
      0L,
      CursorRootSlots,
      (entries - original_entries).to_int64(),
      1,
    )
    is Some(extra) &&
    @execution.checked_preparation_add_product(
      physical.execution_scratch,
      extra,
      1L,
    )
    is Some(scratch) else {
    return Err(Physical(InvalidLimits))
  }
  let (retained, execution) = match
    @resources.reservation_capacity_amounts(
      physical.ledger,
      physical.reservation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  guard @execution.checked_preparation_add_product(execution, extra, 1L)
    is Some(execution) else {
    return Err(Physical(InvalidLimits))
  }
  // This is construction workspace on the current reader's reservation.
  // Retain it through the existing response and cleanup acknowledgement.
  match
    grow_row_run_memory(
      physical.ledger,
      physical.reservation,
      retained,
      execution,
    ) {
    Ok(_) => physical.execution_scratch = scratch
    Err(issue) => return Err(issue)
  }
  if !row_capture_input_live(run, receipt) {
    return Err(InvalidState)
  }
  Ok(entries)
}

///|
/// Logical work remains the existing managed child's cumulative total. A
/// closed attempt may only observe its requested stop, never capture success.
pub fn advance_row_capture(
  run : RowRun,
  quantum : Int32,
) -> Result[(Bool, Int64), RowHostIssue] {
  if run.configuration is InputConfiguration(_) {
    return advance_input_row_capture(run, quantum)
  }
  guard run.residual is Some(residual) else { return Err(InvalidState) }
  let execution = @local.guarded_relation_execution(residual.execution)
  let poll = match @local.advance_managed_provider(execution, quantum) {
    Ok(value) => value
    Err(issue) => {
      abort_row_run(run)
      return Err(residual.failure(issue))
    }
  }
  let work = match @local.managed_provider_cumulative_work(execution) {
    Ok(value) => value
    Err(issue) => {
      abort_row_run(run)
      return Err(ResidualWork(issue))
    }
  }
  match poll {
    @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) =>
      Ok((false, work))
    @local.Complete(_, ..) => {
      if run.closed || !row_capture_input_live(run, residual.receipt) {
        return Err(InvalidState)
      }
      Ok((true, work))
    }
    @local.Failed(issue, ..) => {
      abort_row_run(run)
      Err(residual.failure(issue))
    }
    @local.AwaitIo(..) | @local.Stopped(..) | @local.CarrierComplete(_, ..) =>
      Err(InvalidState)
  }
}

///|
/// Only the private input buffer or a stopped local residual may be drained
/// synchronously. A live child must return through the original stop owner.
pub fn row_capture_cleanup_is_local(run : RowRun) -> Bool {
  guard run.closed else { return false }
  match run.residual {
    Some(residual) =>
      @local.managed_provider_stopped(
        @local.guarded_relation_execution(residual.execution),
      )
    None =>
      run.configuration is InputConfiguration(_) &&
      !(run.attempt.state is InputStopping({ constructing: true, .. }))
  }
}

///|
/// A failed or stopped child remains owned and retryable until cleanup confirms.
/// Do not return its reservation merely because the physical reader has stopped.
pub fn cleanup_row_capture(run : RowRun) -> Result[Bool, RowHostIssue] {
  if run.configuration is InputConfiguration(_) {
    return Ok(cleanup_input_row_capture(run, 64))
  }
  guard run.residual is Some(residual) else {
    return if run.closed && run.physical is None {
      Ok(retire_closed_row_evidence(run.attempt))
    } else {
      Ok(true)
    }
  }
  guard run.closed else { return Ok(false) }
  let result = @local.cleanup_managed_provider(
    @local.guarded_relation_execution(residual.execution),
  ).map_err(issue => RowHostIssue::Residual(issue))
  if result is Ok(true) {
    run.residual = None
    if run.physical is None {
      return Ok(retire_closed_row_evidence(run.attempt))
    }
  }
  result
}

///|
/// Cleanup retry may advance only a child whose original RowRun is closed.
/// The earlier close requested cancellation; no new Compute or capture can
/// start here. Keep the same child and reservation while stop remains pending.
pub fn advance_row_capture_cleanup(
  run : RowRun,
  quantum : Int32,
) -> Result[Bool, RowHostIssue] {
  if !run.closed || quantum <= 0 {
    return Err(InvalidState)
  }
  if run.configuration is InputConfiguration(_) {
    return Ok(
      cleanup_input_row_capture(run, quantum) &&
      advance_closed_row_listing_report_cleanup(run, quantum) &&
      advance_row_input_companion_cleanup(run),
    )
  }
  match cleanup_row_capture(run) {
    Ok(true) =>
      return Ok(advance_closed_row_listing_report_cleanup(run, quantum))
    Ok(false) => ()
    Err(issue) => return Err(issue)
  }
  guard run.residual is Some(residual) else { return Err(InvalidState) }
  // A stopped reader can still own incremental cleanup. Retry that same
  // cleanup without resuming an already terminal Compute child.
  if @local.managed_provider_stopped(
      @local.guarded_relation_execution(residual.execution),
    ) {
    return Ok(false)
  }
  match
    @local.advance_managed_provider(
      @local.guarded_relation_execution(residual.execution),
      quantum,
    ) {
    Ok(_) =>
      cleanup_row_capture(run).map(ready => {
        ready && advance_closed_row_listing_report_cleanup(run, quantum)
      })
    Err(issue) => Err(Residual(issue))
  }
}

///|
/// The identities were hashed by streaming the original rows. Fund their
/// actual wire debit before transferring the capture to its consumer.
fn fund_measured_query_wire(
  physical : RowPhysical,
  limits : @planning.QueryRetentionLimits,
  retained_bytes~ : Int32,
  received_bytes~ : Int32,
) -> Result[Unit, RowHostIssue] {
  let credit = row_initial_wire_credit(limits)
  let extra = Int64::max(0L, retained_bytes.to_int64() - credit)
  let received = Int64::max(0L, received_bytes.to_int64() - credit)
  if extra == 0L && received == 0L {
    return Ok(())
  }
  let (retained, execution) = match
    @resources.reservation_capacity_amounts(
      physical.ledger,
      physical.reservation,
    ) {
    Ok(amounts) => amounts
    Err(issue) => return Err(Physical(issue))
  }
  guard @execution.checked_preparation_add_product(retained, extra, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(execution, extra + received, 1L)
    is Some(execution) else {
    return Err(Physical(InvalidLimits))
  }
  grow_row_run_memory(
    physical.ledger,
    physical.reservation,
    retained,
    execution,
  )
}
