///|
/// The scan owns this reservation through child stop and verified cleanup.
/// Growth is a cumulative peak, not a charge per row or per resume.
struct QueryResidualWorkspace {
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  prepaid : Int64
  mut roots : Int64
  mut funded : Int64
  mut failure : (@resources.LedgerIssue, @resources.PublicationByteRefusal?)?
}

///|
pub fn query_residual_workspace(
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  prepaid : Int64,
) -> QueryResidualWorkspace {
  { ledger, reservation, prepaid, roots: 0L, funded: 0L, failure: None, }
}

///|
/// Keys and bound response roots survive across child polls. They overlap
/// the measured peak and cannot be covered by the child's idle scratch.
pub fn QueryResidualWorkspace::reserve_input_roots(
  self : Self,
  bytes : Int64,
  live : () -> Bool,
) -> Result[Unit, @execution.WorkspaceGrowthIssue] {
  if bytes < 0L || self.funded != 0L || self.roots != 0L {
    return Err(WorkspaceUnavailable)
  }
  self.roots = bytes
  self.reserve(0L, live)
}

///|
fn QueryResidualWorkspace::reserve(
  self : Self,
  amount : Int64,
  live : () -> Bool,
) -> Result[Unit, @execution.WorkspaceGrowthIssue] {
  self.failure = None
  if amount < 0L || self.prepaid < 0L || !live() {
    return Err(WorkspaceUnavailable)
  }
  let (retained, execution) = match
    @resources.reservation_capacity_amounts(self.ledger, self.reservation) {
    Ok(value) => value
    Err(issue) => {
      self.failure = Some((issue, None))
      return Err(WorkspaceUnavailable)
    }
  }
  // The receipt owner supplies only idle scratch from this reservation.
  // A retained output and temporary roots share one measured high water mark.
  guard self.prepaid <= execution else { return Err(WorkspaceUnavailable) }
  guard @execution.checked_preparation_add_product(
      self.roots,
      Int64::max(0L, amount - self.prepaid),
      1L,
    )
    is Some(extra) else {
    self.failure = Some((InvalidLimits, None))
    return Err(WorkspaceUnavailable)
  }
  if extra <= self.funded {
    return Ok(())
  }
  guard @execution.checked_preparation_add_product(
      execution,
      extra - self.funded,
      1L,
    )
    is Some(total) else {
    self.failure = Some((InvalidLimits, None))
    return Err(WorkspaceUnavailable)
  }
  let refusal = Ref(None)
  match
    @resources.grow_execution_reservation_capacity(
      self.ledger,
      self.reservation,
      retained,
      total,
      refusal~,
    ) {
    Ok(_) => {
      self.funded = extra
      if live() {
        Ok(())
      } else {
        Err(WorkspaceUnavailable)
      }
    }
    Err(issue) => {
      self.failure = Some((issue, refusal.val))
      if issue is ExecutionLimit {
        Err(WorkspaceBudgetUnavailable)
      } else {
        Err(WorkspaceUnavailable)
      }
    }
  }
}

///|
pub(all) enum QueryResidualPreparationIssue {
  Guard(@execution.FixedInputGuardIssue)
  Input(@execution.ProducerReadIssue)
  Local(@connector.FixedComputeIssue)
}

///|
/// Prepare the existing guarded child from the caller's bound receipt.
/// The acquisition owner retains admission, liveness, and cleanup.
pub fn prepare_query_residual_execution(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
  workspace~ : QueryResidualWorkspace,
) -> Result[GuardedRelationExecution, QueryResidualPreparationIssue] {
  let (sequence, measured) = match
    @execution.prepare_fixed_input_guard_roots(
      @query.query_generated_sequence(query),
      max_value_bytes,
      true,
      measurement,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Guard(issue))
  }
  let sequence = match
    @execution.bind_generated_workspace_growth(
      sequence,
      execution,
      @resources.ledger_admission_limits(workspace.ledger).execution_bytes,
      amount => workspace.reserve(amount, live),
      // Use the admitted output builder's measured backing. Its row roots
      // are logical receipts, not a second generic node per wire byte.
      meter_retained_outputs=true,
    ) {
    Ok(bound) => bound
    Err(issue) => return Err(Local(@connector.Execution(issue)))
  }
  let read = match
    @execution.prepare_supplied_relation_read(
      @query.query_sequence_owner(query),
      @query.query_receipt_input_index(query),
      @query.query_receipt_rows(receipt),
      live,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  prepare_guarded_supplied_relation(
    sequence,
    read,
    execution,
    measured,
    max_output_rows,
    max_value_bytes,
    max_name_bytes~,
  ).map_err(issue => Local(issue))
}

///|
pub(all) enum ClientQueryResidualIssue {
  InvalidLimits
  ForeignReceipt
  InputUnavailable
  UnsupportedProgram
  Local(@connector.FixedComputeIssue)
  Input(@execution.ProducerReadIssue)
  Guard(@execution.FixedInputGuardIssue)
}

///|
struct ClientQueryResidual {
  query : @query.QuerySequence
  receipt : @query.QueryReceipt
  owner : GuardedRelationExecution
  max_rows : Int32
  max_value_bytes : Int32
  execution_limits : @execution.SequenceExecutionLimits
  measurement_limits : @execution.FixedInputGuardMeasureLimits
}

///|
pub fn client_query_residual_execution(
  residual : ClientQueryResidual,
) -> ManagedProviderExecution {
  guarded_relation_execution(residual.owner)
}

///|
/// Drop only the private execution of a stopped, detachable chain. Its
/// accepted output and original input stay live until issuer cleanup.
pub fn ClientQueryResidual::release_completed_workspace(
  self : Self,
) -> Result[Bool, @connector.FixedComputeIssue] {
  let state = self.owner.state
  guard state.accepted &&
    !state.cancelled &&
    state.phase is Finished &&
    state.output is Some(_) &&
    managed_provider_stopped(self.owner.execution) else {
    return Ok(false)
  }
  guard state.child is Some(child) else { return Ok(true) }
  // Guarded supplied relations use the built-in family. Reuse its original
  // detachability proof, including the final child, before attempting cleanup.
  guard managed_provider_stopped(child) &&
    managed_provider_cumulative_work(child) is Ok(_) &&
    relation_chain_reclaimed_prefix(
      state.sequence,
      state.execution,
      self.measurement_limits,
      [],
    ) ==
    @execution.generated_sequence_step_count(state.sequence) else {
    return Ok(false)
  }
  state.release_workspace()
}

///|
/// Return only the guarded completion for this exact query and receipt.
/// Acquisition still owns transport, issuer and capture admission checks.
pub fn client_query_residual_output(
  residual : ClientQueryResidual,
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  max_rows : Int32,
  max_value_bytes : Int32,
) -> @execution.CompletedOutput? {
  guard physical_equal(residual.query, query) &&
    physical_equal(residual.receipt, receipt) &&
    residual.max_rows == max_rows &&
    residual.max_value_bytes == max_value_bytes else {
    return None
  }
  guarded_relation_completed_output(residual.owner)
}

///|
pub fn start_client_query_residual(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
  workspace~ : QueryResidualWorkspace,
) -> Result[ManagedProviderExecution, ClientQueryResidualIssue] {
  prepare_client_query_residual(
    query,
    receipt,
    live,
    execution,
    measurement,
    max_output_rows,
    max_value_bytes,
    max_name_bytes~,
    workspace~,
  ).map(client_query_residual_execution)
}

///|
/// Execute only the already admitted acquisition prefix. The acquisition owner
/// retains source authority and all receipt/capture guards. This returns a
/// normal Local child, not a captured observation or publication authority.
/// Keep `live` tied to that acquisition until the child confirms its stop.
pub fn prepare_client_query_residual(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
  workspace~ : QueryResidualWorkspace,
) -> Result[ClientQueryResidual, ClientQueryResidualIssue] {
  if max_output_rows < 0 ||
    max_value_bytes < 0 ||
    max_name_bytes < 0 ||
    execution.max_work < 0 {
    return Err(InvalidLimits)
  }
  if !@query.query_receipt_matches(receipt, query) {
    return Err(ForeignReceipt)
  }
  if !live() {
    return Err(InputUnavailable)
  }
  let owner = match
    prepare_query_residual_execution(
      query,
      receipt,
      live,
      execution,
      measurement,
      max_output_rows,
      max_value_bytes,
      max_name_bytes~,
      workspace~,
    ) {
    Ok(value) => value
    Err(Guard(issue)) => return Err(Guard(issue))
    Err(Input(issue)) => return Err(Input(issue))
    Err(Local(issue)) => return Err(Local(issue))
  }
  Ok({
    query,
    receipt,
    owner,
    max_rows: max_output_rows,
    max_value_bytes,
    execution_limits: execution,
    measurement_limits: measurement,
  })
}

///|
pub fn client_query_residual_receipt(
  residual : ClientQueryResidual,
) -> @query.QueryReceipt {
  residual.receipt
}

///|
pub fn client_query_residual_matches_limits(
  residual : ClientQueryResidual,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> Bool {
  let original = residual.measurement_limits
  physical_equal(residual.execution_limits, execution) &&
  original.max_work == measurement.max_work &&
  original.max_bytes == measurement.max_bytes &&
  original.max_nodes == measurement.max_nodes &&
  original.max_depth == measurement.max_depth
}

///|
pub fn QueryResidualWorkspace::refusal(
  self : Self,
) -> (@resources.LedgerIssue, @resources.PublicationByteRefusal?)? {
  self.failure
}

///|
pub fn QueryResidualWorkspace::charged(self : Self) -> Int64 {
  self.funded
}
