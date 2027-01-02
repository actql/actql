///|
// A physical sub-scope of the same one-shot consuming execution. An attempted
// foreign call is cleanup-only until its actual result is retained here.
#derive(Eq)
priv enum InstalledArenaOriginalReadConsumerScope {
  ConsumerScopeNew
  ConsumerScopeOpen
  ConsumerScopeLeft
  ConsumerScopeCleanupOnly
}

///|
/// The existing read Owner's issued consuming view. The original read keeps
/// this reference until its existing physical close/settlement succeeds.
/// No Ledger, copied descriptor, second reservation or cleanup state escapes.
struct InstalledArenaOriginalReadConsumer {
  host : InstalledArenaHost
  read : InstalledArenaOriginalRead
  consumer : @resources.FundedReadConsumer[InstalledArenaOriginalRead]
  workspace : @buffers.WorkspaceLoan
  initial_retained_bytes : Int64
  initial_execution_bytes : Int64
  mut retained_bytes : Int64
  mut execution_bytes : Int64
  mut reusable_bytes : Int64
  mut reusable_read_proof : Int64
  // A control relocation duty, never a physical retirement acknowledgement.
  mut working_snapshot_pending : Bool
  mut scope : InstalledArenaOriginalReadConsumerScope
}

///|
/// Claim the original read once, before allocating a consuming control or
/// execution. These are the caller's complete simultaneous-envelope quotes,
/// not an intake limit, permission or proof of a normal numerical profile.
/// Claiming intentionally makes the old available-pair port unavailable.
pub fn InstalledArenaHost::prepare_domain_original_read_consumer(
  self : InstalledArenaHost,
  read : InstalledArenaOriginalRead,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[InstalledArenaOriginalReadConsumer, InstalledArenaOriginalReadIssue] {
  match self.require_domain_original_read_current(read) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if read.consumer is Some(_) {
    return Err(Read(@resources.SpentClaim))
  }
  guard read.claim is Some(claim) && read.workspace is Some(workspace) else {
    return Err(Read(@resources.IncompleteInventory))
  }
  let consumer = match
    @resources.claim_funded_read_preparation(
      claim, read, retained_bytes, execution_bytes,
    ) {
    Err(issue) => return Err(Read(issue))
    Ok(value) => value
  }
  // The original claim retains the consuming control even if this later
  // managed allocation fails; existing read cleanup still owns that claim.
  let view : InstalledArenaOriginalReadConsumer = {
    host: self,
    read,
    consumer,
    workspace,
    initial_retained_bytes: retained_bytes,
    initial_execution_bytes: execution_bytes,
    retained_bytes: read.funded_retained_bytes,
    execution_bytes: read.funded_execution_bytes,
    reusable_bytes: 0L,
    reusable_read_proof: 0L,
    working_snapshot_pending: false,
    scope: ConsumerScopeNew,
  }
  read.consumer = Some(view)
  Ok(view)
}

///|
fn InstalledArenaHost::original_domain_read_consumer(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  if !physical_equal(view.host, self) {
    return Err(Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)))
  }
  match self.original_domain_read(view.read) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard view.read.consumer is Some(original) &&
    physical_equal(original, view) &&
    view.read.workspace is Some(workspace) &&
    physical_equal(workspace, view.workspace) else {
    return Err(Read(@resources.ForeignOrigin))
  }
  Ok(())
}

///|
/// Preserve the original consumer's snapshot/token/phase checks. Stopping,
/// handoff, changed capacity and retired physical domains cannot resume a read.
/// The old pair's availability is deliberately not reinterpreted or revived.
pub fn InstalledArenaHost::require_domain_original_read_consumer_current(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match self.original_domain_read_consumer(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let read = view.read
  if view.scope == ConsumerScopeCleanupOnly ||
    !read.ready ||
    read.closing ||
    read.closed ||
    view.workspace.closing ||
    view.workspace.stopped ||
    view.workspace.cleaned ||
    view.workspace.settled {
    return Err(Read(@resources.CleanupPending))
  }
  match self.require_domain_read_current(read.domain) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  guard @resources.funded_read_consumer_origin(view.consumer) is Some(origin) &&
    physical_equal(origin, read) &&
    @resources.funded_read_consumer_available(
      view.consumer,
      read,
      view.retained_bytes,
      view.execution_bytes,
    ) else {
    return Err(Read(@resources.ChangedOriginalState))
  }
  Ok(())
}

///|
/// Only the already recorded original WorkspaceLoan is borrowed. DATA cannot
/// construct this view or supply another loan with an equal byte declaration.
pub fn InstalledArenaHost::borrow_domain_original_read_consumer_workspace(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[@buffers.WorkspaceLoan, InstalledArenaOriginalReadIssue] {
  self
  .require_domain_original_read_consumer_current(view)
  .map(_ => view.workspace)
}

///|
/// Enter the consuming phase once before physical work. A failed physical
/// enter retains this same started consumer for original cleanup; it never
/// resets the ticket, creates another claim or retries the protected read.
pub fn InstalledArenaHost::enter_domain_original_read_consumer(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match self.require_domain_original_read_consumer_current(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    @resources.enter_funded_read_consumer(
      view.consumer,
      view.read,
      view.retained_bytes,
      view.execution_bytes,
    ) {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  self.enter_original_consumer_scope(view)
}

///|
/// Leave uses registered original identity even after stop/current refusal.
/// This is only the physical scope ACK. Managed material/escaped outputs must
/// still retire before the original read Owner can acknowledge final cleanup.
pub fn InstalledArenaHost::leave_domain_original_read_consumer(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match self.original_domain_read_consumer(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let normal = view.scope == ConsumerScopeOpen
  // An interruption or failed leave must never publish a reusable sub-scope.
  view.scope = ConsumerScopeCleanupOnly
  match self.leave_domain_original_read(view.read) {
    Err(issue) => Err(issue)
    Ok(_) => {
      if normal {
        view.scope = ConsumerScopeLeft
      }
      Ok(())
    }
  }
}

///|
fn InstalledArenaHost::enter_original_consumer_scope(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  view.scope = ConsumerScopeCleanupOnly
  match self.enter_domain_read(view.read.domain) {
    Err(issue) => Err(Domain(issue))
    Ok(_) => {
      view.scope = ConsumerScopeOpen
      Ok(())
    }
  }
}

///|
/// Resume only this same consuming execution after an actual successful leave.
/// This enters no second Resource claim, ticket, reservation or logical read.
/// A failed/unknown physical entry or leave remains cleanup-only permanently.
pub fn InstalledArenaHost::resume_domain_original_read_consumer_scope(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match self.require_domain_original_read_consumer_current(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if view.scope != ConsumerScopeLeft {
    return Err(Read(@resources.SpentClaim))
  }
  self.enter_original_consumer_scope(view)
}

///|
/// Extend this SAME entered Read consumer before constructing its complete
/// next coexistence envelope. Core mutates the original reservation, not a
/// second token/Root or a handed-off capacity. This does not acquire a mapping:
/// the actual Native domain and constructor backing remain separate duties.
pub fn InstalledArenaHost::grow_domain_original_read_consumer_capacity(
  self : InstalledArenaHost,
  view : InstalledArenaOriginalReadConsumer,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match self.original_domain_read_consumer(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let read = view.read
  if view.scope != ConsumerScopeOpen ||
    !read.ready ||
    read.closing ||
    read.closed ||
    view.workspace.closing ||
    view.workspace.stopped ||
    view.workspace.cleaned ||
    view.workspace.settled {
    return Err(Read(@resources.CleanupPending))
  }
  if retained_bytes < view.retained_bytes ||
    execution_bytes < view.execution_bytes {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  // Retain this cleanup duty before the fallible Resource call can construct
  // or publish a child-owned snapshot, including a partial/refused outcome.
  view.working_snapshot_pending = true
  // The imported original's current callback is inside the one Resource
  // mutation. Do not repeat it in a pre-check or replace its nominal binding.
  match
    @resources.grow_funded_read_consumer_capacity(
      view.consumer,
      read,
      retained_bytes,
      execution_bytes,
    ) {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  view.retained_bytes = retained_bytes
  view.execution_bytes = execution_bytes
  read.funded_retained_bytes = retained_bytes
  read.funded_execution_bytes = execution_bytes
  Ok(())
}

///|
/// Physical space for a C-owned byte copy made under this original Read.
pub fn InstalledArenaOriginalRead::physical_copy_buffer_extent(
  self : InstalledArenaOriginalRead,
  bytes : Int64,
) -> Int64? {
  self.domain.backing.physical_copy_buffer_extent(bytes)
}

///|
/// Observe the backing provider's control scope before allocating routing metadata.
pub fn InstalledArenaOriginalRead::physical_control_scope_clear(
  self : InstalledArenaOriginalRead,
) -> Bool {
  self.domain.backing.physical_control_scope_clear()
}

///|
/// Fund the next original constructor peak, then obtain actual backing on its
/// SAME Native domain. Repeated phases take a maximum over the original base;
/// they do not accumulate temporary peaks or refund an earlier reservation.
pub fn InstalledArenaHost::prepare_domain_original_read_construction(
  self : InstalledArenaHost,
  read : InstalledArenaOriginalRead,
  retained_bytes : Int64,
  execution_bytes : Int64,
  contiguous_bytes : Int64,
  optional_limit~ : Bool = false,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  self
  .prepare_domain_original_read_construction_outcome(
    read,
    retained_bytes,
    execution_bytes,
    contiguous_bytes,
    optional_limit~,
  )
  .bind(require_original_read_construction)
}

///|
/// Only a refusal before placement can return a recoverable limit.
pub fn InstalledArenaHost::prepare_domain_original_read_construction_outcome(
  self : Self,
  read : InstalledArenaOriginalRead,
  retained_bytes : Int64,
  execution_bytes : Int64,
  contiguous_bytes : Int64,
  optional_limit~ : Bool,
) -> Result[@resources.LedgerIssue?, InstalledArenaOriginalReadIssue] {
  guard physical_equal(read.domain.host, self) &&
    read.consumer is Some(view) &&
    read.domain.domain is Some(_) &&
    retained_bytes >= 0L &&
    execution_bytes >= 0L &&
    @resources.valid_working_placement(contiguous_bytes) &&
    retained_bytes <= 9223372036854775807L - view.initial_retained_bytes &&
    execution_bytes <= 9223372036854775807L - view.initial_execution_bytes else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let retained_peak = view.initial_retained_bytes + retained_bytes
  let execution_peak = view.initial_execution_bytes + execution_bytes
  // Proof charged with reusable work remains live after the work returns.
  // The regular constructor's metadata argument does not include that proof.
  let alongside = view.reusable_bytes + view.reusable_read_proof
  guard retained_peak <= 9223372036854775807L - alongside &&
    execution_peak <= 9223372036854775807L - alongside else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let retained = Int64::max(view.retained_bytes, retained_peak + alongside)
  let execution = Int64::max(view.execution_bytes, execution_peak + alongside)
  self.prepare_original_read_absolute_construction(
    read,
    retained,
    execution,
    contiguous_bytes,
    optional_limit~,
  )
}

///|
/// Back one new simultaneously retained frame on this SAME current Read.
/// Unlike a replaceable temporary peak, its constructor overlaps everything
/// already funded. Existing reservations are neither refunded nor reissued.
pub fn InstalledArenaHost::prepare_domain_original_read_retained_construction(
  self : Self,
  read : InstalledArenaOriginalRead,
  retained_bytes : Int64,
  execution_bytes : Int64,
  contiguous_bytes : Int64,
  optional_limit~ : Bool = false,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  guard physical_equal(read.domain.host, self) &&
    read.consumer is Some(view) &&
    view.retained_bytes >= 0L &&
    view.execution_bytes >= 0L &&
    retained_bytes >= 0L &&
    execution_bytes >= 0L &&
    @resources.valid_working_placement(contiguous_bytes) &&
    retained_bytes <= 9223372036854775807L - view.retained_bytes &&
    execution_bytes <= 9223372036854775807L - view.execution_bytes else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  self
  .prepare_original_read_absolute_construction(
    read,
    view.retained_bytes + retained_bytes,
    view.execution_bytes + execution_bytes,
    contiguous_bytes,
    optional_limit~,
  )
  .bind(require_original_read_construction)
}

///|
/// Reserve a reusable part of the original Read alongside its ordinary
/// constructors and retained proof. The caller accounts for every live loan
/// in live_bytes. Only the high-water mark stays reserved in the Read.
pub fn InstalledArenaHost::prepare_domain_original_read_reusable_construction(
  self : Self,
  read : InstalledArenaOriginalRead,
  live_bytes : Int64,
  retained_proof : Int64,
  contiguous_bytes : Int64,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  guard read.consumer is Some(view) &&
    live_bytes >= 0L &&
    retained_proof >= 0L &&
    @resources.valid_working_placement(contiguous_bytes) else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let peak = Int64::max(view.reusable_bytes, live_bytes)
  let increase = peak - view.reusable_bytes
  guard retained_proof <= 9223372036854775807L - increase else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let added = increase + retained_proof
  guard added <= 9223372036854775807L - view.retained_bytes &&
    added <= 9223372036854775807L - view.execution_bytes else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  self
  .prepare_original_read_absolute_construction(
    read,
    view.retained_bytes + added,
    view.execution_bytes + added,
    contiguous_bytes,
  )
  .bind(require_original_read_construction)
  .map(_ => {
    view.reusable_bytes = peak
    view.reusable_read_proof += retained_proof
  })
}

///|
// Shared actual-backing mutation for temporary peaks and simultaneous frames.
// No extra imported current callback is added by either projection above.
fn InstalledArenaHost::prepare_original_read_absolute_construction(
  self : Self,
  read : InstalledArenaOriginalRead,
  retained : Int64,
  execution : Int64,
  contiguous_bytes : Int64,
  optional_limit~ : Bool = false,
) -> Result[@resources.LedgerIssue?, InstalledArenaOriginalReadIssue] {
  guard physical_equal(read.domain.host, self) &&
    read.consumer is Some(view) &&
    read.domain.domain is Some(_) else {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  guard read.ledger is Some(ledger) && read.live is Some(live) else {
    return Err(Read(@resources.IncompleteInventory))
  }
  let usage = @resources.ledger_usage(ledger)
  if usage.reserved_retention_bytes < read.funded_retained_bytes ||
    usage.reserved_execution_bytes < read.funded_execution_bytes {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let reserved_retained = usage.reserved_retention_bytes -
    read.funded_retained_bytes
  if usage.held_bytes < 0L ||
    usage.held_bytes > 9223372036854775807L - reserved_retained {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  let other_retained = usage.held_bytes + reserved_retained
  let other_execution = usage.reserved_execution_bytes -
    read.funded_execution_bytes
  if other_retained < 0L ||
    other_execution < 0L ||
    retained > 9223372036854775807L - other_retained ||
    execution > 9223372036854775807L - other_execution {
    return Err(Read(@resources.Resource(@resources.InvalidCharge)))
  }
  // Non-grant policy/current check -> real same-domain acquisition -> SAME
  // child window publication. The original Read reservation grows only after
  // this actual backing exists; constructor geometry is never a logical sum.
  let placement = if @resources.has_managed_allocator_placement() {
    contiguous_bytes
  } else {
    0L
  }
  match
    read.domain.backing.prepare_backed_original_read_working(
      self,
      live,
      read,
      other_retained + retained,
      other_execution + execution,
      placement,
    ) {
    Err(BeforeReadPlacement(limit)) => {
      // Only an optional constructor can decline without abandoning its
      // caller's work. A partially constructed original stays cleanup-only.
      if optional_limit {
        return Ok(Some(limit))
      }
      view.scope = ConsumerScopeCleanupOnly
      return Err(Domain(Accounting(@resources.Resource(limit))))
    }
    Err(ReadWorkingFailure(issue)) => {
      view.scope = ConsumerScopeCleanupOnly
      return Err(Domain(issue))
    }
    Ok(_) => ()
  }
  self
  .grow_domain_original_read_consumer_capacity(view, retained, execution)
  .map(_ => None)
}

///|
fn require_original_read_construction(
  declined : @resources.LedgerIssue?,
) -> Result[Unit, InstalledArenaOriginalReadIssue] {
  match declined {
    Some(limit) => Err(Domain(Accounting(@resources.Resource(limit))))
    None => Ok(())
  }
}
