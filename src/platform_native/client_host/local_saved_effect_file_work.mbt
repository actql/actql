///|
// Caller custody on the same Effect invocation. Arena/Resource/FS/Journal remain the
// owners of their respective acknowledgements; this record issues none.
pub(all) struct NativeLocalSavedEffectFileWork {
  mut capacity : @execution.ExecutionCapacity
  mut application_base_retained : Int64?
  mut retained_ack_bytes : Int64
  mut entry : @arena.InstalledArenaNonModelWorkEntry?
  mut ledger : @resources.Ledger?
  mut reservation : @resources.Reservation?
  mut child : @row_file.NativeRelationFileTargetIO?
  acknowledgments : Array[
    (
      @row_file.NativeRelationFileSelection,
      @row_file.NativeRelationFileReplacementAck,
    ),
  ]
  receipts : Array[NativeFileEffectRowTerminal]
  mut received : Int64
  mut submitted : Int64
  mut response_pending : NativePendingFileEffectResponse?
  mut publication : NativeFileEffectPublication?
}

///|
// The existing file implementation runs serially. Its one live decoder/Writer
// peak overlaps actually retained original ACK bytes and checked row slots.
// Future ACK bodies are not allocated or reserved at each row's page maximum.
// Requests remain on their already-backed original Read, not copied here.
pub fn saved_effect_file_application_capacity(
  row_count : Int32,
  physical : @execution.ExecutionCapacity,
  retained_ack_bytes : Int64,
) -> @execution.ExecutionCapacity? {
  if row_count < 0 || retained_ack_bytes < 0L {
    return None
  }
  let count = row_count.to_int64()
  let controls = native_file_frontier_construction(
    {
      // Work, entry/reservation/optional controls and one original child;
      // ACK and receipt backings, and one pending response with borrowed inputs.
      // The registered terminal observation carries the retained Run state.
      record_headers: 31L + 12L * count,
      reference_slots: 92L + 32L * count,
      // One operation kind per retained receipt and one for the rechecked row.
      scalar_words: 30L + 13L * count,
      owned_utf16_units: 0L,
      owned_wire_bytes: retained_ack_bytes,
    },
    count,
  )
  guard @execution.preparation_representation_cost(controls) is Some(extra) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(physical),
      extra,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(physical),
      extra,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
/// Before any ACK is live the observation array and Core's row-CID lookup
/// overlap the one physical reader. Row CIDs are borrowed from the Preview.
/// Each current version retains one SHA-256 CID. Fund the array slots,
/// lookup entries and their growing backing before reading the first row.
fn saved_file_target_capacity(
  row_count : Int32,
  physical : @execution.ExecutionCapacity,
  retained_ack_bytes : Int64,
  observe : Bool,
) -> @execution.ExecutionCapacity? {
  let application = saved_effect_file_application_capacity(
    row_count, physical, retained_ack_bytes,
  )
  if !observe || row_count == 0 {
    return application
  }
  let rows = row_count.to_int64()
  guard application is Some(capacity) &&
    @execution.preparation_representation_cost({
      record_headers: 6L + 3L * rows,
      reference_slots: 8L + 12L * rows,
      scalar_words: 8L + 4L * rows,
      owned_utf16_units: 71L * rows,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(guards) else {
    return None
  }
  saved_effect_file_next_phase_capacity(guards, capacity)
}

///|
// Keep all original restoration material beside the next constructor. This
// composes DATA only; an entered original constructor must acquire physical
// backing before the same reservation can grow beyond its current window.
pub fn saved_effect_file_next_phase_capacity(
  original : @execution.ExecutionCapacity,
  phase : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  let old_retained = @execution.execution_capacity_retained_bytes(original)
  guard @execution.checked_preparation_add_product(
      old_retained,
      @execution.execution_capacity_retained_bytes(phase),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      old_retained,
      @execution.execution_capacity_execution_bytes(phase),
      1L,
    )
    is Some(overlap) else {
    return None
  }
  @execution.execution_capacity(
    retained,
    Int64::max(@execution.execution_capacity_execution_bytes(original), overlap),
  )
}

///|
pub(all) enum NativeLocalSavedEffectEntryIssue {
  EffectEntryUnavailable
  EffectEntryCapacity
  EffectEntry(@arena.InstalledArenaNonModelWorkEntryIssue)
}

///|
/// Retain the original Effect work and any attempted physical entry before it
/// can fail. The caller keeps both through the same Read and business scope.
pub fn NativeLocalJournalCapture::prepare_saved_effect_file_work_in_original_read(
  self : Self,
  execution : @arena.InstalledArenaRetainedExecution,
  capacity : @execution.ExecutionCapacity,
  retain : (NativeLocalSavedEffectFileWork) -> Unit,
) -> Result[Bool, NativeLocalSavedEffectEntryIssue] {
  guard !self.closing &&
    self.original_resources is Some(resources) &&
    !resources.interrupted &&
    resources.active_phase is Some(@arena.HostRead) else {
    return Err(EffectEntryUnavailable)
  }
  let work : NativeLocalSavedEffectFileWork = {
    capacity,
    application_base_retained: None,
    retained_ack_bytes: 0L,
    entry: None,
    ledger: None,
    reservation: None,
    child: None,
    acknowledgments: [],
    receipts: [],
    received: 0L,
    submitted: 0L,
    response_pending: None,
    publication: None,
  }
  retain(work)
  guard resources.host.prepare_domain_nonmodel_work_entry(
      resources.pair,
      resources.read,
      execution,
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
    )
    is Some(acquired) else {
    return Err(EffectEntryUnavailable)
  }
  match acquired {
    Ok(@arena.ReadyNonModelWorkEntry(entry)) => {
      work.entry = Some(entry)
      Ok(true)
    }
    Ok(@arena.PendingNonModelWorkEntry(entry)) => {
      work.entry = Some(entry)
      Ok(false)
    }
    Err(issue) => Err(EffectEntry(issue))
  }
}

///|
/// Construct the saved approval with the restored File Work's original
/// capacity and scope. The CLI and SDK only supply the active owner check.
pub fn NativeLocalSavedEffectFileWork::construct_saved_approval(
  self : Self,
  review : NativeLocalSavedEffectReview,
  record_bytes : Int32,
  action : NativeLocalEffectCheckpointAction,
  current_work : () -> Bool,
  report_placement : (NativeLocalSavedEffectPlacementIssue) -> Unit,
  verify_request_value_policy~ : ((String) -> String?)? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.entry is Some(entry) else {
    return Err(OriginalResourceScopePending)
  }
  review.construct_approval_in_entered_constructor(
    entry,
    record_bytes,
    action,
    () => self.capacity,
    capacity => self.capacity = capacity,
    () => self.entry is Some(_) && current_work(),
    report_placement,
    verify_request_value_policy~,
  )
}

///|
/// Grow the same entry before any target, result registration or physical
/// handoff. Keep the attempted capacity when the original scope refuses it.
pub fn NativeLocalSavedEffectFileWork::grow_in_original_read(
  self : Self,
  capacity : @execution.ExecutionCapacity,
) -> Result[Bool, NativeLocalSavedEffectEntryIssue] {
  guard self.entry is Some(entry) &&
    self.ledger is None &&
    self.child is None &&
    self.reservation is None &&
    self.acknowledgments.is_empty() &&
    self.receipts.is_empty() &&
    self.publication is None &&
    self.response_pending is None else {
    return Err(EffectEntryUnavailable)
  }
  guard saved_effect_file_next_phase_capacity(self.capacity, capacity)
    is Some(combined) else {
    return Err(EffectEntryCapacity)
  }
  self.capacity = combined
  entry
  .grow_in_original_read(
    @execution.execution_capacity_retained_bytes(combined),
    @execution.execution_capacity_execution_bytes(combined),
  )
  .map(_ => true)
  .map_err(issue => EffectEntry(issue))
}

///|
pub(all) enum NativeLocalSavedEffectCleanupIssue {
  Pending
  Physical(@row_file.NativeRelationFileIssue)
  Resource(@resources.LedgerIssue)
}

///|
/// Return the existing File owner and its transfer token in the same entered
/// business scope, preserving an unconfirmed response for reconciliation.
pub fn NativeLocalSavedEffectFileWork::finish_business_children(
  self : Self,
) -> Result[Unit, NativeLocalSavedEffectCleanupIssue] {
  guard self.ledger is Some(ledger) else { return Ok(()) }
  if self.child is Some(child) {
    match child.close() {
      Ok(true) => self.child = None
      Ok(false) => return Err(Pending)
      Err(issue) => return Err(Physical(issue))
    }
  }
  if self.response_pending is Some(_) {
    return Err(Pending)
  }
  self.acknowledgments.clear()
  self.acknowledgments.shrink_to_fit()
  if self.reservation is Some(reservation) {
    match @resources.settle_reservation(ledger, reservation) {
      Ok(_) => self.reservation = None
      Err(issue) => return Err(Resource(issue))
    }
  }
  guard self.entry is Some(entry) && entry.finish_business_cleanup() else {
    return Err(Pending)
  }
  self.ledger = None
  Ok(())
}

///|
/// Retire the captured application only after returning the bound Store and
/// Journal operation. Keep the original owner alive while a child is pending.
pub fn NativeLocalSavedEffectFileWork::retire_after_store_return(
  self : Self,
) -> Bool {
  guard self.child is None &&
    self.reservation is None &&
    self.ledger is None &&
    self.response_pending is None &&
    self.publication is None else {
    return false
  }
  self.receipts.clear()
  self.receipts.shrink_to_fit()
  match self.entry {
    Some(entry) =>
      if entry.close_after_original_return() {
        self.entry = None
        true
      } else {
        false
      }
    None => true
  }
}
