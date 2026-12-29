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
pub fn QueryResidualWorkspace::refusal(
  self : Self,
) -> (@resources.LedgerIssue, @resources.PublicationByteRefusal?)? {
  self.failure
}

///|
pub fn QueryResidualWorkspace::charged(self : Self) -> Int64 {
  self.funded
}

///|
/// Attach the receipt owner's existing reservation to this child. The
/// connector receives a bound Sequence without custody of the Ledger.
pub fn QueryResidualWorkspace::bind_sequence(
  self : Self,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  live : () -> Bool,
) -> Result[@execution.GeneratedSequence, @execution.SequenceRunIssue] {
  @execution.bind_generated_workspace_growth(
    sequence,
    execution,
    @resources.ledger_admission_limits(self.ledger).execution_bytes,
    amount => self.reserve(amount, live),
    // Use the admitted output builder's measured backing. Its row roots
    // are logical receipts, not a second generic node per wire byte.
    meter_retained_outputs=true,
  )
}
