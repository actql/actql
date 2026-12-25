///|
/// One trusted execution domain's bounded subledger. The provisioning attempt
/// and process-local byte envelope belong to the parent; independent Store
/// allocations require their own owner and are not released by this token.
struct ExecutionDelegation {
  owner : Ledger
  reservation : Reservation
  mut limits : LedgerLimits
  mut planning : Int32
  mut attempts : Int32
  mut reserved_attempts : Int32
  mut live_reservations : Int32
  mut live_delegations : Int32
  mut holdings : Int32
  mut waiting_holdings_ceiling : Int32?
  mut transferred : Int64
  mut uncertain : Int64
}

///|
/// Narrow a request's count and transfer quotas to the original parent's
/// remaining allowance. The physical owner still admits its requested bytes.
pub fn limit_execution_delegation(
  ledger : Ledger,
  requested : LedgerLimits,
) -> LedgerLimits {
  let available = ledger_admission_limits(ledger)
  let usage = ledger_usage(ledger)
  let remaining_attempts = available.attempts -
    usage.attempts -
    usage.reserved_attempts
  let remaining_transfer = available.transfer_bytes -
    usage.transferred_bytes -
    usage.uncertain_transfer_bytes -
    usage.reserved_transfer_bytes
  {
    ..requested,
    planning_work: Int32::min(
      requested.planning_work,
      available.planning_work - usage.planning_work,
    ),
    attempts: Int32::min(
      requested.attempts,
      Int32::max(0, remaining_attempts - 1),
    ),
    holdings: Int32::min(
      requested.holdings,
      available.holdings - usage.holdings,
    ),
    transfer_bytes: Int64::min(requested.transfer_bytes, remaining_transfer),
  }
}

///|
pub fn reserve_execution_delegation(
  ledger : Ledger,
  limits : LedgerLimits,
  retained : Int64,
  execution : Int64,
) -> Result[ExecutionDelegation, LedgerIssue] {
  match create_ledger(limits) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if retained < limits.retained_bytes || execution < limits.execution_bytes {
    return Err(InvalidCharge)
  }
  match check_original_delegation_slot(ledger) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let u = ledger.usage
  if limits.planning_work >
    ledger.limits.planning_work - u.planning_work - ledger.delegated_planning {
    return Err(PlanningLimit)
  }
  // Leave one attempt for provisioning itself; subtraction avoids overflow.
  let attempts = ledger.limits.attempts -
    u.attempts -
    u.reserved_attempts -
    ledger.delegated_attempts
  if attempts <= 0 || limits.attempts > attempts - 1 {
    return Err(AttemptLimit)
  }
  if limits.holdings >
    ledger.limits.holdings - u.holdings - ledger.delegated_holdings {
    return Err(HoldingLimit)
  }
  let reservation = match
    reserve_attempt_current(
      ledger,
      limits.transfer_bytes,
      retained,
      execution,
      None,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  ledger.delegated_planning += limits.planning_work
  ledger.delegated_attempts += limits.attempts
  ledger.delegated_holdings += limits.holdings
  let delegation : ExecutionDelegation = {
    owner: ledger,
    reservation,
    limits,
    planning: 0,
    attempts: 0,
    reserved_attempts: 0,
    live_reservations: 0,
    live_delegations: 0,
    holdings: 0,
    waiting_holdings_ceiling: None,
    transferred: 0L,
    uncertain: 0L,
  }
  ledger.usage = {
    ..ledger.usage,
    live_delegations: ledger.usage.live_delegations + 1,
  }
  record_original_delegation(ledger, delegation)
  Ok(delegation)
}

///|
/// Trusted execution-domain handoff consumes only this original provisioning
/// attempt. Reservation alone is not physical use; repeated handoff accounting
/// is idempotent, while foreign, closed or no-longer-current owners refuse.
pub fn consume_execution_delegation_attempt(
  ledger : Ledger,
  value : ExecutionDelegation,
) -> Result[Unit, LedgerIssue] {
  if !physical_equal(ledger, value.owner) {
    return Err(ForeignOwner)
  }
  consume_reserved_attempt(ledger, value.reservation)
}

///|
pub fn execution_delegation_limits(value : ExecutionDelegation) -> LedgerLimits {
  value.limits
}

///|
/// The installed in-process child is between physical scopes. Return its
/// spare live slots while it waits and borrow available slots on reentry.
/// Consumed counters, held allocations and subordinate loans stay charged.
fn resize_waiting_execution_holdings(
  value : ExecutionDelegation,
  child : Ledger,
  waiting : Bool,
) -> Result[Unit, LedgerIssue] {
  let parent = value.owner
  let current = child.limits.holdings
  guard !physical_equal(child, parent) && current == value.limits.holdings else {
    return Err(ForeignOwner)
  }
  reservation_check_current(parent, value.reservation)
  .bind(_ => check_original_resources_mutable_current(child))
  .map(_ => {
    let target = if waiting {
      if value.waiting_holdings_ceiling is None {
        value.waiting_holdings_ceiling = Some(current)
      }
      Int32::max(
        value.holdings,
        child.usage.holdings + child.delegated_holdings,
      )
    } else {
      let ceiling = value.waiting_holdings_ceiling.unwrap_or(current)
      let available = parent.limits.holdings -
        parent.delegated_holdings -
        parent.usage.holdings
      let next = current + Int32::min(ceiling - current, available)
      if next == ceiling {
        value.waiting_holdings_ceiling = None
      }
      next
    }
    if target != current {
      parent.delegated_holdings += target - current
      value.limits = { ..value.limits, holdings: target, }
      child.limits = { ..child.limits, holdings: target, }
    }
  })
}

///|
/// Installed Host accounting only, not a connector completion claim. Reports
/// are cumulative, bounded and monotonic. Unreported allowances stay reserved.
pub fn report_execution_delegation(
  ledger : Ledger,
  value : ExecutionDelegation,
  usage : LedgerUsage,
) -> Result[Unit, LedgerIssue] {
  if !physical_equal(ledger, value.owner) {
    return Err(ForeignOwner)
  }
  match reservation_check(ledger, value.reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  report_execution_delegation_current(ledger, value, usage)
}

///|
fn report_execution_delegation_current(
  ledger : Ledger,
  value : ExecutionDelegation,
  usage : LedgerUsage,
) -> Result[Unit, LedgerIssue] {
  if !physical_equal(ledger, value.owner) {
    return Err(ForeignOwner)
  }
  if !value.reservation.open {
    return Err(ClosedReservation)
  }
  let limits = value.limits
  if usage.planning_work < value.planning ||
    usage.planning_work > limits.planning_work ||
    usage.attempts < value.attempts ||
    usage.attempts > limits.attempts ||
    usage.reserved_attempts < 0 ||
    usage.reserved_attempts > limits.attempts - usage.attempts ||
    usage.live_reservations < 0 ||
    usage.live_delegations < 0 ||
    usage.holdings < 0 ||
    usage.holdings > limits.holdings ||
    usage.transferred_bytes < value.transferred ||
    usage.transferred_bytes > limits.transfer_bytes ||
    usage.uncertain_transfer_bytes < value.uncertain ||
    usage.uncertain_transfer_bytes >
    limits.transfer_bytes - usage.transferred_bytes ||
    usage.reserved_transfer_bytes < 0L ||
    usage.reserved_transfer_bytes >
    limits.transfer_bytes -
    usage.transferred_bytes -
    usage.uncertain_transfer_bytes ||
    usage.held_bytes < 0L ||
    usage.held_bytes > limits.retained_bytes ||
    usage.reserved_retention_bytes < 0L ||
    usage.reserved_retention_bytes > limits.retained_bytes - usage.held_bytes ||
    usage.reserved_execution_bytes < 0L ||
    usage.reserved_execution_bytes > limits.execution_bytes ||
    usage.peak_retention_bytes <
    usage.held_bytes + usage.reserved_retention_bytes ||
    usage.peak_retention_bytes > limits.retained_bytes {
    return Err(InvalidCharge)
  }
  for
    (current, previous, next) in [
      (
        ledger.usage.reserved_attempts,
        value.reserved_attempts,
        usage.reserved_attempts,
      ),
      (ledger.usage.holdings, value.holdings, usage.holdings),
      (
        ledger.usage.live_reservations,
        value.live_reservations,
        usage.live_reservations,
      ),
      (
        ledger.usage.live_delegations,
        value.live_delegations,
        usage.live_delegations,
      ),
    ] {
    if (next >= previous && next - previous > 2147483647 - current) ||
      (next < previous && previous - next > current) {
      return Err(InvalidCharge)
    }
  }
  // All validation precedes mutation. The original transfer reservation still
  // contains exactly the unreported allowance, even after earlier checkpoints.
  match
    charge_transfer_current(
      ledger,
      value.reservation,
      usage.transferred_bytes - value.transferred,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  ledger.delegated_planning -= usage.planning_work - value.planning
  let uncertain = usage.uncertain_transfer_bytes - value.uncertain
  value.reservation.transfer -= uncertain
  ledger.usage = {
    ..ledger.usage,
    uncertain_transfer_bytes: ledger.usage.uncertain_transfer_bytes + uncertain,
    reserved_transfer_bytes: ledger.usage.reserved_transfer_bytes - uncertain,
  }
  ledger.delegated_attempts -= usage.attempts -
    value.attempts +
    (usage.reserved_attempts - value.reserved_attempts)
  ledger.delegated_holdings -= usage.holdings - value.holdings
  ledger.usage = {
    ..ledger.usage,
    planning_work: ledger.usage.planning_work +
    (usage.planning_work - value.planning),
    attempts: ledger.usage.attempts + (usage.attempts - value.attempts),
    reserved_attempts: ledger.usage.reserved_attempts +
    (usage.reserved_attempts - value.reserved_attempts),
    live_reservations: ledger.usage.live_reservations +
    (usage.live_reservations - value.live_reservations),
    live_delegations: ledger.usage.live_delegations +
    (usage.live_delegations - value.live_delegations),
    holdings: ledger.usage.holdings + (usage.holdings - value.holdings),
  }
  value.planning = usage.planning_work
  value.attempts = usage.attempts
  value.reserved_attempts = usage.reserved_attempts
  value.live_reservations = usage.live_reservations
  value.live_delegations = usage.live_delegations
  value.holdings = usage.holdings
  value.transferred = usage.transferred_bytes
  value.uncertain = usage.uncertain_transfer_bytes
  Ok(())
}

///|
/// Call only after confirmed execution-domain stop. An exact final accounting
/// snapshot permits returning unused allowance. Without it, consume the entire
/// remaining quota conservatively; a crash must not reset cumulative budgets.
/// This does not acknowledge independent Store cleanup or result durability.
pub fn settle_execution_delegation(
  ledger : Ledger,
  value : ExecutionDelegation,
  final_usage : LedgerUsage?,
) -> Result[Unit, LedgerIssue] {
  match reservation_check(ledger, value.reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Missing final accounting retains possible physical use, including a
  // zero-transfer provisioning attempt. Domain-stop ACK only returns live
  // occupation; it cannot turn an unobserved start into unused allowance.
  if final_usage is None {
    match consume_reserved_attempt_current(ledger, value.reservation) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let usage = match final_usage {
    Some(usage) => usage
    None => {
      let limits = value.limits
      {
        planning_work: limits.planning_work,
        attempts: limits.attempts,
        reserved_attempts: 0,
        holdings: 0,
        live_reservations: 0,
        live_delegations: 0,
        transferred_bytes: value.transferred,
        uncertain_transfer_bytes: limits.transfer_bytes - value.transferred,
        reserved_transfer_bytes: 0L,
        held_bytes: 0L,
        reserved_retention_bytes: 0L,
        reserved_execution_bytes: 0L,
        peak_retention_bytes: limits.retained_bytes,
      }
    }
  }
  match report_execution_delegation_current(ledger, value, usage) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  ledger.delegated_planning -= value.limits.planning_work - value.planning
  ledger.delegated_attempts -= value.limits.attempts -
    value.attempts -
    value.reserved_attempts
  ledger.delegated_holdings -= value.limits.holdings - value.holdings
  match settle_reservation_current(ledger, value.reservation) {
    Err(issue) => Err(issue)
    Ok(_) => {
      // Only this confirmed domain-stop boundary retires its last reported
      // live occupation. Consumed and uncertain usage is left unchanged.
      ledger.usage = {
        ..ledger.usage,
        reserved_attempts: ledger.usage.reserved_attempts -
        value.reserved_attempts,
        holdings: ledger.usage.holdings - value.holdings,
        live_reservations: ledger.usage.live_reservations -
        value.live_reservations,
        live_delegations: ledger.usage.live_delegations -
        value.live_delegations -
        1,
      }
      retire_original_delegation(ledger, value)
      Ok(())
    }
  }
}
