///|
priv enum NativeOriginalReadMetadataUse {
  Operation
  HostInstallation
  Borrowed(NativeLocalReadMetadata)
}

///|
priv struct NativeOriginalReadEntry {
  original : NativeLocalJournalOriginalResources
  host : NativeLocalHostConnection
  opened_here : Bool
  metadata : NativeLocalReadMetadata
  ownership : NativeOriginalReadMetadataUse
}

///|
// One entered preparation inside the same Journal's original Read. A prepared
// same-pair capture opens inside this call, so trusted opening and command work
// share one source observation. An already-open capture observes current state
// afresh at this public entry; cached open success never selects that shortcut.
// A saved delivery may carry its admitted package through its own scopes.
// SQLite currentness and the original Read's lifetime still belong to each scope.
pub fn[T] NativeLocalJournalCapture::with_original_read(
  self : NativeLocalJournalCapture,
  operation : (NativeLocalHostConnection) -> T,
  resume_result~ : NativeLocalReadPolicyBinding? = None,
  transfer~ : NativeLocalReadTransfer? = None,
  retained_metadata? : NativeLocalReadMetadata,
) -> Result[T, NativeLocalAdoptionIssue] {
  let ownership = retained_metadata
    .map(owner => NativeOriginalReadMetadataUse::Borrowed(owner))
    .unwrap_or(Operation)
  // An authorization refusal is the operation's reply. It cannot become a
  // physical Read or cleanup failure on the next call to this same Host.
  match transfer {
    None => self.with_original_read_owned(operation, resume_result, ownership)
    Some(read) =>
      self
      .with_original_read_owned(
        host => read.with_original_read(self, () => operation(host)),
        resume_result,
        ownership,
      )
      .bind(value => value)
  }
}

///|
fn[T] NativeLocalJournalCapture::with_original_read_owned(
  self : Self,
  operation : (NativeLocalHostConnection) -> T,
  resume_result : NativeLocalReadPolicyBinding?,
  ownership : NativeOriginalReadMetadataUse,
) -> Result[T, NativeLocalAdoptionIssue] {
  let entry = match self.begin_original_read(resume_result, ownership) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let result = entry.original.stage(@arena.HostRead, () => {
    entry.host.epoch.begin_operation(entry.opened_here)
    self.original_read_reply(operation(entry.host))
  })
  self.finish_original_read(entry, result)
}

///|
/// Stream one delivery at a time from this Journal's retained Store. A
/// waiting sink holds no Store operation or authority from an earlier Read.
pub async fn[T] NativeLocalJournalCapture::with_original_delivery_turn(
  self : Self,
  operation : async () -> T,
) -> T {
  self.delivery_turn.acquire()
  defer self.delivery_turn.release()
  // An active sink still owns its terminal write when its caller aborts.
  @async.protect_from_cancel(operation)
}

///|
pub fn NativeLocalJournalCapture::original_read_is_entered(self : Self) -> Bool {
  self.read_operation.is_entered()
}

///|
/// Only a live original may report temporary Read contention.
pub fn NativeLocalJournalCapture::original_read_return_issue(
  self : Self,
) -> NativeLocalAdoptionIssue? {
  if self.read_operation_issue is Some(issue) {
    return Some(issue)
  }
  if self.closing || !(self.opening is JournalAcquired(_)) {
    return Some(Closed)
  }
  guard self.original_resources is Some(original) &&
    !original.interrupted &&
    !self.read_operation.is_invalidated() else {
    return Some(OriginalResourceScopePending)
  }
  None
}

///|
/// Park until the original Read is available. A Model transport can return
/// this Read before its provider response arrives.
pub async fn NativeLocalJournalCapture::wait_for_original_read_return(
  self : Self,
  available : () -> Bool,
  abort~ : () -> NativeLocalAdoptionIssue? = () => None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  while true {
    if abort() is Some(issue) {
      return Err(issue)
    }
    if self.original_read_return_issue() is Some(issue) {
      return Err(issue)
    }
    if !self.original_read_is_entered() && available() {
      return Ok(())
    }
    self.read_returned.wait()
  } nobreak {
    Ok(())
  }
}

///|
pub fn NativeLocalJournalCapture::notify_original_read_return(
  self : Self,
) -> Unit {
  self.read_returned.broadcast()
}

///|
/// Preserve the same Read owner for an asynchronous request. The callback
/// must exchange that Read for its admitted Business scope before waiting
/// on physical work and return the Business scope before its final Read.
pub async fn[T] NativeLocalJournalCapture::with_original_read_async(
  self : Self,
  operation : async (NativeLocalHostConnection) -> T noraise,
  retained_metadata? : NativeLocalReadMetadata,
) -> Result[T, NativeLocalAdoptionIssue] noraise {
  let ownership = retained_metadata
    .map(owner => NativeOriginalReadMetadataUse::Borrowed(owner))
    .unwrap_or(Operation)
  self.with_original_read_async_owned(operation, ownership)
}

///|
/// The installed Site and Runtime become part of this Host's retained basis.
pub async fn[T] NativeLocalJournalCapture::with_original_installation_read(
  self : Self,
  operation : async (NativeLocalHostConnection) -> T noraise,
) -> Result[T, NativeLocalAdoptionIssue] noraise {
  self.with_original_read_async_owned(operation, HostInstallation)
}

///|
async fn[T] NativeLocalJournalCapture::with_original_read_async_owned(
  self : Self,
  operation : async (NativeLocalHostConnection) -> T noraise,
  ownership : NativeOriginalReadMetadataUse,
) -> Result[T, NativeLocalAdoptionIssue] noraise {
  let entry = match self.begin_original_read(None, ownership) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match entry.original.enter_stage(@arena.HostRead, false) {
    Err(issue) => return self.finish_original_read(entry, Err(issue))
    Ok(_) => ()
  }
  let read : NativeLocalAsyncRead = {
    entry,
    prepared_binding: None,
    returned: false,
  }
  self.async_read = Some(read)
  entry.host.epoch.begin_operation(entry.opened_here)
  let output = operation(entry.host)
  guard !read.returned &&
    self.async_read is Some(current) &&
    physical_equal(read, current) else {
    return Err(
      self.read_operation_issue.unwrap_or(OriginalResourceScopePending),
    )
  }
  self.async_read = None
  let current = read.entry
  self.finish_original_read(
    current,
    current.original.finish_stage(self.original_read_reply(output), false),
  )
}

///|
fn NativeLocalJournalCapture::return_async_model_read(
  self : Self,
  original : NativeLocalJournalOriginalResources,
  host : NativeLocalHostConnection,
  read : NativeLocalAsyncRead,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let entry = read.entry
  guard !read.returned &&
    entry.ownership is Borrowed(_) &&
    physical_equal(entry.original, original) &&
    physical_equal(entry.host, host) &&
    self.async_read is Some(current) &&
    physical_equal(read, current) else {
    return Err(OriginalResourceScopePending)
  }
  let left = original.finish_stage(Ok(()), false)
  if left is Ok(_) {
    read.prepared_binding = host.journal.operation_prepared_binding
  }
  self.async_read = None
  read.returned = true
  // Leave the physical Read and detach the active metadata. Model Work keeps
  // that same borrowed extent while another operation enters this Host.
  self.finish_original_read(entry, left)
}

///|
fn NativeLocalJournalCapture::enter_returned_async_model_read(
  self : Self,
  read : NativeLocalAsyncRead,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  guard read.returned &&
    self.async_read is None &&
    self.opening is JournalAcquired(host) &&
    physical_equal(host, read.entry.host) &&
    read.entry.ownership is Borrowed(metadata) else {
    return Err(OriginalResourceScopePending)
  }
  let entry = match self.begin_original_read(None, Borrowed(metadata)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match entry.original.enter_stage(@arena.HostRead, false) {
    Err(issue) => self.finish_original_read(entry, Err(issue))
    Ok(_) => {
      read.entry = entry
      self.async_read = Some(read)
      read.returned = false
      entry.host.epoch.begin_operation(entry.opened_here)
      // Freshly check the physical Read above. Only the immutable compiler
      // correspondence follows this Read; authority and observations do not.
      entry.host.journal.operation_prepared_binding = read.prepared_binding
      read.prepared_binding = None
      Ok(entry.host)
    }
  }
}

///|
fn NativeLocalJournalCapture::begin_original_read(
  self : Self,
  resume_result : NativeLocalReadPolicyBinding?,
  ownership : NativeOriginalReadMetadataUse,
) -> Result[NativeOriginalReadEntry, NativeLocalAdoptionIssue] {
  if self.closing ||
    self.read_operation.is_entered() ||
    self.read_operation_issue is Some(_) {
    return Err(
      self.read_operation_issue.unwrap_or(OriginalResourceScopePending),
    )
  }
  guard self.original_resources is Some(original) else {
    return Err(InvalidInput)
  }
  if original.store_operation is Some(_) || original.metadata_read is Some(_) {
    return Err(OriginalResourceScopePending)
  }
  self.flush_observation_callbacks()
  if resume_result is Some(binding) &&
    !(self.opening is JournalAcquired(host) &&
    binding.capture is Some(owner) &&
    physical_equal(self, owner) &&
    physical_equal(host, binding.host)) {
    return Err(CustodyLost)
  }
  // Retire any earlier operation before opening. A successful opening can
  // then retain its actual row through this same closed entry.
  self.clear_read_operation_facts()
  let opened_here = self.opening is JournalNotAttempted
  if opened_here {
    match self.open().issue() {
      None => ()
      Some(JournalAdoption(issue)) => return Err(issue)
      Some(_) => return Err(InvalidInput)
    }
  }
  guard self.opening is JournalAcquired(host) else { return Err(InvalidInput) }
  let metadata = match ownership {
    Borrowed(owner) => owner
    Operation | HostInstallation => original.lend_metadata()
  }
  guard original.use_metadata(metadata) else {
    return Err(OriginalResourceScopePending)
  }
  let mut entered_metadata = false
  defer (if !entered_metadata {
    original.finish_metadata_read(
      metadata,
      ownership,
      retain_installation=false,
    )
  })
  host.journal.admitted_publications.clear()
  host.journal.replace_admitted_run(None, None)
  if !opened_here {
    host.journal.admitted_adoption = None
    native_timing_count(32)
    match
      original.check_journal_current(
        host,
        retained_runtime=resume_result is Some(_),
      ) {
      Err(issue) => {
        // A returned Read can observe the same adopted Account afresh. The
        // next entry still requires the exact bytes and the full original fence.
        if !(issue is AccountChangedInPlace) {
          self.read_operation_issue = Some(issue)
        }
        return Err(issue)
      }
      Ok(_) => ()
    }
  }
  guard self.read_operation.try_enter() is Some(entered) else {
    return Err(OriginalResourceScopePending)
  }
  self.read_operation = entered
  host.journal.operation_active = true
  entered_metadata = true
  Ok({ original, host, opened_here, metadata, ownership, })
}

///|
fn[T] NativeLocalJournalCapture::original_read_reply(
  self : Self,
  output : T,
) -> Result[T, NativeLocalAdoptionIssue] {
  match self.read_operation_issue {
    Some(issue) => Err(issue)
    None => Ok(output)
  }
}

///|
fn[T] NativeLocalJournalCapture::finish_original_read(
  self : Self,
  entry : NativeOriginalReadEntry,
  result : Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  let host = entry.host
  if result is Err(issue) && self.read_operation_issue is None {
    self.read_operation_issue = Some(issue)
  }
  self.read_operation = @host.client_journal_read_operation_idle()
  host.journal.operation_active = false
  host.journal.admitted_publications.clear()
  self.clear_read_operation_facts()
  host.journal.replace_admitted_run(None, None)
  host.journal.admitted_adoption = None
  let returned = entry.original.return_retired_run_decodes(
    result is Ok(_) && !host.journal.fenced && !entry.original.interrupted,
    host.journal,
  )
  entry.original.finish_metadata_read(
    entry.metadata,
    entry.ownership,
    retain_installation=result is Ok(_),
  )
  // This is the one closed trusted Native command callback. Its internal
  // reads and phase exchanges do not create another authorization boundary.
  // The actual Read leave/return and any recorded failure remain with stage.
  self.flush_observation_callbacks()
  self.notify_original_read_return()
  if returned {
    result
  } else {
    result.bind(_ => Err(OriginalResourceScopePending))
  }
}

///|
fn NativeLocalJournalOriginalResources::finish_metadata_read(
  self : Self,
  metadata : NativeLocalReadMetadata,
  ownership : NativeOriginalReadMetadataUse,
  retain_installation~ : Bool,
) -> Unit {
  guard self.metadata_read is Some(active) && physical_equal(active, metadata) else {
    return
  }
  self.metadata_read = None
  // The Read has released its own facts. An independently routed Store
  // does not own them. A caller can retain its metadata with Borrowed.
  match ownership {
    Operation => ignore(self.return_metadata(metadata))
    Borrowed(_) => ()
    HostInstallation => {
      if retain_installation {
        self.host_metadata_retained += metadata.retained
      }
      ignore(self.return_metadata(metadata))
    }
  }
}

///|
// Suspend only the currently entered same Read. The full existing fence owns
// Runtime, SQLite transaction and original configuration/adoption checks. Run
// custody belongs to the selected target reader. Then resume this original
// scope, without reissuing a consuming claim.
// A failed leave/exchange remains cleanup-only with its first actual issue.
pub fn NativeLocalJournalCapture::check_current_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  native_timing_count(18)
  if self.closing || self.read_operation_issue is Some(_) {
    return Err(
      self.read_operation_issue.unwrap_or(OriginalResourceScopePending),
    )
  }
  if self.read_operation.is_invalidated() {
    return Err(OriginalResourceScopePending)
  }
  guard self.opening is JournalAcquired(host) &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) else {
    return Err(OriginalResourceScopePending)
  }
  if self.read_operation.may_reuse() {
    return self.check_original_read_lifetime()
  }
  native_timing_count(32)
  host.journal.admitted_adoption = None
  match original.host.leave_local_host_phase(original.pair) {
    Err(issue) => {
      let primary = OriginalResourceLeave(None, issue)
      original.interrupted = true
      self.read_operation_issue = Some(primary)
      return Err(primary)
    }
    Ok(_) => original.active_phase = None
  }
  let current = original.check_journal_current(host)
  if current is Err(issue) {
    self.read_operation_issue = Some(issue)
  }
  if original.interrupted {
    return match current {
      Err(issue) => Err(issue)
      Ok(_) => {
        self.read_operation_issue = Some(OriginalResourceScopePending)
        Err(OriginalResourceScopePending)
      }
    }
  }
  match original.host.enter_local_host_phase(original.pair, @arena.HostRead) {
    Err(issue) => {
      original.interrupted = true
      let primary = self.read_operation_issue.unwrap_or(
        OriginalResources(issue),
      )
      self.read_operation_issue = Some(primary)
      Err(primary)
    }
    Ok(_) => {
      original.active_phase = Some(@arena.HostRead)
      current
    }
  }
}

///|
/// Selected original bytes under the full same-pair current fence. This is
/// neither a discovered configuration nor a Provider or execution grant.
pub fn NativeLocalJournalCapture::selected_configuration_in_original_read(
  self : NativeLocalJournalCapture,
  name : String,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) else { return Err(InvalidInput) }
  // The command entry validated this retained original. Pure selection does
  // not restage configuration or inspect its filesystem generation again.
  if self.read_operation.may_reuse() {
    return match
      host.session.settings.files.iter().find_first(file => file.name == name) {
      Some(file) => Ok(file.body)
      None => Err(InvalidInput)
    }
  }
  host.session.selected_configuration(name)
}

///|
/// Return the originally admitted Account, with all current checks retained.
/// Its presence is not an allow decision for the command or a business Run.
pub fn NativeLocalJournalCapture::configuration_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) else { return Err(InvalidInput) }
  Ok(host.session.configuration)
}

///|
/// Identify the adopted parent of this canonical Journal and Publication.
/// The active capture retains the locked state descriptor through both closes.
pub fn NativeLocalJournalCapture::publication_parent_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[@filesystem.NativeFileOwnership, NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) &&
    host.session.canonical_journal is Some(_) &&
    host.session.root.private_ownership() is Ok(current) &&
    current == host.session.root_ownership else {
    return Err(CustodyLost)
  }
  host.session.parent.private_ownership().map_err(issue => Filesystem(issue))
}

///|
/// Stop this capture and finish only its own recorded pending phase exchange.
/// This is not a Root/Reader/DB/Library/context/domain retirement ACK. Another
/// Runtime's entered phase remains with that Runtime's original cleanup port.
pub fn NativeLocalJournalCapture::finish_pending_original_scope(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.closing = true
  match self.original_resources {
    Some(original) => original.finish_pending_leave()
    None => Ok(())
  }
}

///|
// The trusted command may prepare its checked Compute facility in outer
// control before durable admission. This exchange retains the same operation
// facts; it invokes no application callback and admits no new authority.
pub fn NativeLocalJournalCapture::suspend_original_read_for_preparation(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.check_original_read_lifetime() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.read_operation.may_reuse() &&
    self.original_resources is Some(original) &&
    original.store_operation is None else {
    return Err(OriginalResourceScopePending)
  }
  match original.host.leave_local_host_phase(original.pair) {
    Ok(_) => {
      original.active_phase = None
      Ok(())
    }
    Err(issue) => {
      let primary = OriginalResourceLeave(None, issue)
      original.interrupted = true
      self.read_operation_issue = Some(primary)
      self.clear_read_operation_facts()
      Err(primary)
    }
  }
}

///|
pub(all) enum NativeLocalRequestPreparationScopeIssue[ReadIssue, ScopeIssue] {
  SuspendPreparation(ReadIssue)
  EnterPreparation(ScopeIssue)
  LeavePreparation(ScopeIssue)
  ResumePreparation(ReadIssue)
}

///|
/// Borrow the caller's retained execution while the original Read is
/// suspended. Keep a refused body and a failed physical return separately.
pub fn[T, BodyIssue, ReadIssue, ScopeIssue] with_original_request_execution(
  suspend~ : () -> Result[Unit, ReadIssue],
  resume_read~ : () -> Result[Unit, ReadIssue],
  enter : () -> Result[Unit, ScopeIssue],
  prepare : () -> Result[T, BodyIssue],
  leave : () -> Result[Unit, ScopeIssue],
) -> Result[
  (
    Result[T, BodyIssue],
    Result[Unit, NativeLocalRequestPreparationScopeIssue[ReadIssue, ScopeIssue]],
  ),
  NativeLocalRequestPreparationScopeIssue[ReadIssue, ScopeIssue],
] {
  if suspend() is Err(issue) {
    return Err(SuspendPreparation(issue))
  }
  if enter() is Err(issue) {
    return Err(EnterPreparation(issue))
  }
  let prepared = prepare()
  let returned = leave()
    .map_err(issue => LeavePreparation(issue))
    .bind(_ => resume_read().map_err(issue => ResumePreparation(issue)))
  Ok((prepared, returned))
}

///|
// Resume only the same suspended Read. Failed entry or an outstanding parent
// scope spends this operation's facts and remains original cleanup duty.
pub fn NativeLocalJournalCapture::resume_original_read_after_preparation(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing &&
    self.read_operation.may_reuse() &&
    self.read_operation_issue is None &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is None else {
    return Err(
      self.read_operation_issue.unwrap_or(OriginalResourceScopePending),
    )
  }
  let result = match
    original.host.require_local_host_consuming_read_current(
      original.pair,
      original.read,
    ) {
    Err(issue) => Err(OriginalResources(issue))
    Ok(_) =>
      original.host
      .enter_local_host_phase(original.pair, @arena.HostRead)
      .map_err(issue => OriginalResources(issue))
  }
  match result {
    Ok(_) => {
      original.active_phase = Some(@arena.HostRead)
      Ok(())
    }
    Err(issue) => {
      original.interrupted = true
      self.read_operation_issue = Some(issue)
      self.clear_read_operation_facts()
      Err(issue)
    }
  }
}

///|
// Existing physical identity/lifetime observation only. This cannot admit
// config, Account, a Run, a new scope or any cleanup acknowledgment.
fn NativeLocalJournalCapture::check_original_read_lifetime(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let result = if self.closing || self.read_operation_issue is Some(_) {
    Err(self.read_operation_issue.unwrap_or(OriginalResourceScopePending))
  } else if self.read_operation.is_invalidated() {
    Err(OriginalResourceScopePending)
  } else if self.opening is JournalAcquired(host) &&
    !host.closed &&
    !host.journal.fenced &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) {
    match
      original.host.observe_local_host_consuming_read_scope(
        original.pair,
        original.read,
      ) {
      Ok(@arena.ReadEntered) => Ok(())
      Ok(_) => Err(OriginalResourceScopePending)
      Err(issue) => Err(OriginalResources(issue))
    }
  } else {
    Err(OriginalResourceScopePending)
  }
  if result is Err(issue) && self.read_operation.is_entered() {
    if self.read_operation_issue is None {
      self.read_operation_issue = Some(issue)
    }
    self.clear_read_operation_facts()
  }
  result
}

///|
// Trusted Store/business routing temporarily leaves the original Read. That
// physical exchange is not a second public operation or a new configuration
// admission. Keep actual pair/runtime lifetime and the SQLite fence; reuse
// this command's already admitted source and retained rows only while valid.
fn NativeLocalJournalCapture::check_current_between_original_phases(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let current = if self.closing || self.read_operation_issue is Some(_) {
    Err(self.read_operation_issue.unwrap_or(OriginalResourceScopePending))
  } else if self.opening is JournalAcquired(host) &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is None {
    if host.closed ||
      host.database_closed ||
      host.session_closed ||
      host.session.closed {
      Err(Closed)
    } else if host.session.read_cleanup is Some(issue) {
      Err(issue)
    } else if host.session.initial_signing_failure.val is Some(failure) {
      Err(failure.issue())
    } else if host.journal.fenced {
      Err(Fenced)
    } else if !self.read_operation.is_entered() {
      // A separate public observation must see current originals, including
      // Deny or changed configuration. Open success never admits that entry.
      original.check_journal_current(host)
    } else if !self.read_operation.may_reuse() || !host.journal.operation_active {
      Err(OriginalResourceScopePending)
    } else {
      let lifetime = match
        original.host.observe_local_host_consuming_read_scope(
          original.pair,
          original.read,
        ) {
        Ok(@arena.ReadUnentered) => Ok(())
        Ok(_) => Err(OriginalResourceScopePending)
        Err(issue) => Err(OriginalResources(issue))
      }
      match lifetime {
        Err(issue) => Err(issue)
        Ok(_) => {
          let runtime = match host.packaged_runtime {
            None => Ok(())
            Some(binding) =>
              binding.current
              .local_runtime_require_live()
              .map_err(_ => NativeLocalAdoptionIssue::CustodyLost)
          }
          match runtime {
            Err(issue) => Err(issue)
            Ok(_) =>
              original.stage(@arena.HostSqlite, fn() {
                host.check_binding_fence_in_original_sqlite()
              })
          }
        }
      }
    }
  } else {
    Err(OriginalResourceScopePending)
  }
  if current is Err(issue) && self.read_operation.is_entered() {
    if self.read_operation_issue is None {
      self.read_operation_issue = Some(issue)
    }
    self.clear_read_operation_facts()
  }
  current
}
