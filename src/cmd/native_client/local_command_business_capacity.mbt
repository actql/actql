///|
/// An approval keeps the saved application as its command profile. Only
/// the admitted continuation selects Compute for the original Request.
fn LocalCommandBusinessProfile::select_request_compute(
  self : Self,
  saved_computation : Bool,
) -> Self? {
  match (saved_computation, self.kind) {
    (false, SourceFreeCompute) => Some(self)
    (true, SavedEffectApply) => Some({ ..self, kind: SourceFreeCompute, })
    _ => None
  }
}

///|
// Acquire the existing conservative installed facility BEFORE semantic
// preparation, and before the first durable Submission or Run action. The declared Host maximum is not initialized
// execution capacity. Every partial acquisition remains on this same carrier.
fn LocalCommandPreparationOriginal::prepare_business_request_capacity(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  input : LocalCommandBusinessInput,
  installation~ : LocalRunInstallation? = None,
  saved_computation~ : Bool = false,
) -> Result[Unit, LocalCommandPreparationIssue] {
  self.prepare_business_request_capacity_read(
    CommandJournalRead(capture),
    input,
    installation~,
    saved_computation~,
  )
}

///|
fn LocalCommandPreparationOriginal::prepare_business_request_capacity_read(
  self : LocalCommandPreparationOriginal,
  boundary : LocalCommandRequestRead,
  input : LocalCommandBusinessInput,
  installation~ : LocalRunInstallation? = None,
  saved_computation~ : Bool = false,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.host is Some(host) &&
    boundary.is_current(self) &&
    self.business is Some(business) &&
    business.selected_profile is None &&
    business.domain is None &&
    business.execution is None &&
    business.operation is None &&
    self.backing_scope is None &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    return Err(CommandUnavailable)
  }
  let maximum = business.profile.limits
  // This is the pre-existing installer ceiling, not inferred Program demand.
  // The SAME Request reservation grows within it before each constructor.
  guard business.profile.select_request_compute(saved_computation)
    is Some(selected_profile) else {
    return Err(CommandUnavailable)
  }
  let selected = installation
    .map(original => original.request_limits)
    .unwrap_or(maximum)
  let selected_profile = { ..selected_profile, limits: selected, }
  business.request_input = Some(input)
  if selected.retained_bytes > 9223372036854775807L - selected.execution_bytes {
    return Err(CommandUnavailable)
  }
  // The existing shared Owner quotes its complete fixed Request entrance.
  // The original bootstrap allowance must cover the first Reader and its
  // callbacks within the validated fixed facility.
  guard @local_values.client_request_preparation_control_capacity(
      @local_values.client_local_resource_policy(),
    )
    is Some((control_retained, control_execution)) &&
    native_storage_sum([control_retained, control_execution]) is Ok(control) &&
    native_storage_sum([
      self.profile.read_budget.bootstrap_retained,
      self.profile.read_budget.bootstrap_execution,
    ])
    is Ok(prefix) &&
    prefix >= control &&
    prefix > 0L &&
    prefix <= business.profile.payload_facility_bytes else {
    return Err(CommandUnavailable)
  }
  // Select the immutable facility before any physical attempt.
  business.selected_profile = Some(selected_profile)
  native_timing_amount(53, maximum.retained_bytes)
  native_timing_amount(54, maximum.execution_bytes)
  native_timing_amount(55, selected.retained_bytes)
  native_timing_amount(56, selected.execution_bytes)
  match boundary.suspend(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let acquired = try {
    let scope = command_preparation_value(
      host.borrow_backing().map_err(issue => CommandHost(issue)),
    )
    self.backing_scope = Some(scope)
    command_preparation_value(
      host
      .enter_backing_borrow_scope(scope)
      .map_err(issue => CommandHost(issue)),
    )
    self.backing_entered = true
    let before = self.observe_extent_work(host, scope)
    let acquired = self.prepare_business_domain(host, scope)
    record_command_extent_work(
      before,
      self.observe_extent_work(host, scope),
      46,
    )
    command_preparation_value(acquired)
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => Err(issue)
  }
  // This only returns our original backing borrow; it never retries domain or
  // execution construction. Keep the acquisition error primary if cleanup or
  // restoring the original Read also fails.
  let returned = self.finish_business_backing_scope(host)
  let prepared = match (acquired, returned) {
    (Ok(_), Ok(_)) =>
      try {
        command_preparation_value(self.prepare_business_execution(host, input))
        // The fixed static caller has no Store/Run operation child. Its SAME
        // Request reservation funds parsing, checking and metadata only.
        if input.operation != "check" {
          command_preparation_value(self.prepare_business_operation())
        }
        Ok(())
      } catch {
        LocalCommandPreparationStop(issue) => Err(issue)
      }
    (Err(issue), _) | (_, Err(issue)) => Err(issue)
  }
  let resumed = boundary.resume_read(self)
  match prepared {
    Err(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
    Ok(_) => resumed
  }
}

///|
fn LocalCommandPreparationOriginal::finish_business_backing_scope(
  self : LocalCommandPreparationOriginal,
  host : @initial_arena.InstalledArenaHost,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.backing_scope is Some(scope) else { return Ok(()) }
  if self.backing_entered {
    match host.leave_backing_borrow_scope(scope) {
      Err(issue) => return Err(CommandHost(issue))
      Ok(_) => self.backing_entered = false
    }
  }
  match host.return_backing_borrow(scope) {
    Err(issue) => Err(CommandHost(issue))
    Ok(_) => {
      self.backing_scope = None
      Ok(())
    }
  }
}

///|
// Return the declined Request before writing its refusal or reading a
// competing acceptance. The original Journal Read must reopen successfully.
fn LocalCommandPreparationOriginal::return_refused_business_preparation(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> Unit raise ClientStop {
  guard self.business is Some(business) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  local_host_result(capture.suspend_original_read_for_preparation())
  let closed = self
    .close_business_request_children(business)
    .bind(_ => {
      // Preparation has only allocated the routing metadata. Return it while
      // the original Read is suspended, keeping its Journal for the refusal.
      self.close_business_operation(operation => operation.close_checked())
    })
    .bind(_ => self.close_business_execution())
  let resumed = capture
    .resume_original_read_after_preparation()
    .map_err(issue => CommandAdoption(issue))
  command_preparation_result(closed.bind(_ => resumed))
}

///|
// Retained-run presentation selects the existing Read/SQLite routing only.
// The parsed Compute candidate is not an acquired execution or authority. No
// domain, work Ledger, payload capacity or preparation grant is constructed.
fn LocalCommandPreparationOriginal::prepare_saved_result_operation(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.runtime is Some(runtime) &&
    self.journal_read_open &&
    self.business is Some(business) &&
    business.selected_profile is None &&
    business.domain is None &&
    business.execution is None &&
    business.operation is None &&
    self.backing_scope is None &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    return Err(CommandUnavailable)
  }
  let library = match host.borrow_local_host_sqlite(pair) {
    Ok(value) => value
    Err(issue) => return Err(CommandPair(issue))
  }
  match capture.suspend_original_read_for_preparation() {
    Err(issue) => return Err(CommandAdoption(issue))
    Ok(_) => ()
  }
  let prepared = match
    @local_host.prepare_native_local_original_store_operation(
      capture,
      runtime,
      ScopedLibrary(library),
    ) {
    Ok(operation) => {
      // Retain before the fallible original Read return. The existing child-
      // first business cleanup retires this same routing, Store and failures.
      business.operation = Some(operation)
      Ok(())
    }
    Err(issue) => Err(CommandStoreOperation(issue))
  }
  let resumed = capture
    .resume_original_read_after_preparation()
    .map_err(issue => CommandAdoption(issue))
  match prepared {
    Err(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
    Ok(_) => resumed
  }
}
