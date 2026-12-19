///|
type LocalNativeSavedEffectFileWork = @local_host.NativeLocalSavedEffectFileWork

///|
fn LocalCommandPreparationOriginal::prepare_saved_effect_file_entry(
  self : Self,
  capacity : @execution.ExecutionCapacity,
) -> Unit raise ClientStop {
  guard self.business is Some(business) &&
    business.profile.kind == SavedEffectApply &&
    business.execution is Some(execution) &&
    self.journal is Some(capture) else {
    stop("LocalOriginalEffectEntryUnavailable")
  }
  let prepared = match business.saved_effect_files {
    Some(work) => work.grow_in_original_read(capacity)
    None =>
      capture.prepare_saved_effect_file_work_in_original_read(
        execution,
        capacity,
        work => business.saved_effect_files = Some(work),
      )
  }
  match prepared {
    Ok(true) => ()
    Ok(false) => stop("LocalOriginalEffectEntryPending")
    Err(EffectEntryUnavailable) => stop("LocalOriginalEffectEntryUnavailable")
    Err(EffectEntryCapacity) => stop("LocalOriginalEffectCapacityUnavailable")
    Err(EffectEntry(issue)) => {
      self.retain_primary(CommandSavedFileEntry(issue))
      stop("LocalOriginalEffectEntryUnavailable")
    }
  }
}

///|
fn saved_effect_application_issue(
  issue : @local_host.NativeLocalSavedEffectApplicationIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    Journal(original) => CommandStoreOperation(original)
    Publication(original) => CommandSavedEffectPublication(original)
    Resume(original) => CommandSavedFileResume(original)
    Entry(original) => CommandSavedFileEntry(original)
    Physical(original) => CommandBusinessSource(original)
    Resource(original) => CommandSavedFileResource(original)
  }
}

///|
fn run_saved_effect_application(
  work : () -> Unit raise,
) -> Unit raise ClientStop {
  work() catch {
    @local_host.SavedEffectApplicationInterrupted(message) => stop(message)
    @local_host.SavedEffectApplicationAdmission(issue) =>
      command_preparation_result(Err(saved_effect_application_issue(issue)))
    ClientStop(message) => stop(message)
    _ => stop("LocalOriginalEffectExecutionUnavailable")
  }
}

///|
fn LocalCommandPreparationOriginal::apply_saved_effect_files(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  capacity : @execution.ExecutionCapacity,
  initial_raw : Int64,
) -> Unit raise ClientStop {
  guard self.business is Some(business) &&
    business.profile.kind == SavedEffectApply &&
    business.execution is Some(execution) &&
    business.saved_effect_files is Some(work) &&
    self.host is Some(_) &&
    self.pair is Some(_) &&
    self.read is Some(_) &&
    self.run_observation is Some(observation) else {
    stop("LocalOriginalEffectExecutionUnavailable")
  }
  let report = issue => {
    self.retain_primary(saved_effect_application_issue(issue))
  }
  run_saved_effect_application(() => {
    work.apply_in_original_read(
      capture,
      continuation,
      capacity,
      initial_raw,
      execution,
      observation.operation,
      business.saved_effect_rows,
      action => {
        self.with_business_request(capture, () => {
          run_saved_effect_application(action)
        })
      },
      () => {
        !self.closing &&
        !self.closed &&
        self.primary is None &&
        business.saved_effect_files is Some(actual) &&
        physical_equal(actual, work)
      },
      report,
    )
  })
}

///|
fn LocalCommandPreparationOriginal::close_saved_effect_file_children(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.business is Some(business) &&
    business.saved_effect_files is Some(work) else {
    return Ok(())
  }
  guard self.host is Some(host) && business.execution is Some(execution) else {
    return Err(CommandBusinessChildren)
  }
  match self.close_saved_effect_publication(work) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if work.ledger is Some(_) {
    match business.enter_children_cleanup(host) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match work.finish_business_children() {
      Ok(_) => ()
      Err(Pending) => return Err(CommandBusinessChildren)
      Err(Physical(issue)) => return Err(CommandBusinessSource(issue))
      Err(Resource(issue)) => return Err(CommandSavedFileResource(issue))
    }
    match host.leave_domain_retained_execution(execution) {
      Ok(_) => business.active = false
      Err(issue) => return Err(CommandRetainedExecution(issue))
    }
  } else if business.active {
    match business.enter_children_cleanup(host) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match host.leave_domain_retained_execution(execution) {
      Ok(_) => business.active = false
      Err(issue) => return Err(CommandRetainedExecution(issue))
    }
  }
  // The Store still uses this SAME execution in its cleanup coordinator.
  // Keep the original entry/context until Store, Root and routing metadata
  // acknowledge; completing file children alone cannot retire that context.
  Ok(())
}

///|
fn LocalCommandPreparationOriginal::close_saved_effect_entry_after_stores(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.business is Some(business) &&
    business.saved_effect_files is Some(work) else {
    return Ok(())
  }
  if business.store is Some(_) ||
    business.store_failure is Some(_) ||
    business.operation is Some(_) ||
    business.store_root is Some(_) ||
    business.store_parent is Some(_) ||
    business.active {
    return Err(CommandBusinessChildren)
  }
  let had_entry = work.entry is Some(_)
  if !work.retire_after_store_return() {
    return Err(CommandBusinessChildren)
  }
  if had_entry {
    business.execution = None
  }
  business.saved_effect_files = None
  Ok(())
}
