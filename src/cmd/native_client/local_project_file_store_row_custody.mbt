///|
// The command retains the returned dispatch before leaving its journal
// scope. An acknowledged observation may be considered durably recorded
// only by that same Journal; physical close does not change this state.
priv enum LocalProjectFileStoreDispatchCustody {
  NoReturnedFileStoreDispatch
  FileStoreDispositionPending(@local_host.NativeClientEffectDispatchClaim)
  FileStoreDispositionRetained
}

///|
priv struct LocalProjectFileStoreActiveRow {
  destination : LocalProjectFileStoreDestination
  store : @local_store.Store
  mut selected : (
    @local_filesystem.Root,
    @local_filesystem.NativeFileOwnership,
    String,
  )?
  mut content : LocalProjectFileSavedContent?
  mut transfer : @row_file.NativeFileStoreTransfer?
  mut transport_returned : Bool
  mut content_returned : Bool
  mut capacity : @initial_resources.CapacityReservation?
  mut dispatch_custody : LocalProjectFileStoreDispatchCustody
}

///|
fn LocalProjectFileStoreActiveRow::destination_pending(self : Self) -> Bool {
  (self.transfer is Some(_) && !self.transport_returned) ||
  !self.destination.roots.is_empty() ||
  self.destination.open_failure is Some(_)
}

///|
// Use the exact entered execution. Close the Writer before its Roots; the
// transfer alias can still carry its original observed outcome afterwards.
fn LocalProjectFileStoreActiveRow::close_destination_in_entered_scope(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.transfer is Some(transfer) && !self.transport_returned {
    match transfer.close() {
      Ok(_) => self.transport_returned = true
      Err(issue) => return Err(CommandBusinessSource(issue))
    }
  }
  self.destination.close()
}

///|
// The existing Store owns any Reader and failed Reader on the original
// captured Content. Reconciliation of a previous return call is separate
// from its physical close.
fn LocalProjectFileStoreActiveRow::close_content_in_original_store(
  self : Self,
  terminal? : Bool = false,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.content is Some(content) && !self.content_returned {
    let closed = if terminal {
      content.custody.retry_content_shutdown_cleanup()
    } else {
      content.custody.retry_cleanup()
    }
    match closed {
      Ok(true) => self.content_returned = true
      Ok(false) => return Err(CommandBusinessChildren)
      Err(issue) => return Err(CommandBusinessStore(issue))
    }
  }
  Ok(())
}

///|
// Keep this before run observation retirement, while the same Store,
// original route and retained execution still exist. Shutdown cannot
// replay a dispatch or report a response for an unconfirmed observation.
fn LocalCommandPreparationOriginal::close_saved_file_store_row_before_observation(
  self : Self,
  work : LocalNativeSavedEffectFileWork,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard work.file_store_row is Some(row) else { return Ok(()) }
  guard self.host is Some(host) &&
    self.business is Some(business) &&
    business.saved_effect_files is Some(actual) &&
    physical_equal(actual, work) &&
    business.execution is Some(execution) &&
    self.run_observation is Some(observation) &&
    observation.store is Some(store) &&
    physical_equal(store, row.store) else {
    return Err(CommandBusinessChildren)
  }
  // A failed dispatch check can leave the original Journal flight owing its
  // return on this same captured Read. Return it before entering the Store.
  if observation.journal_operation is Some(journal) {
    match journal.pending_scope() {
      Ok(false) => ()
      Ok(true) =>
        match journal.retry_scope_cleanup() {
          Ok(_) => ()
          Err(issue) => return Err(CommandStoreOperation(issue))
        }
      Err(issue) => return Err(CommandStoreOperation(issue))
    }
  }
  match store.reconcile_original_return() {
    Ok(_) => ()
    Err(issue) => return Err(CommandRunObservationStore(issue))
  }
  match observation.operation.pending_scope() {
    Ok(false) => ()
    Ok(true) =>
      match observation.operation.retry_scope_cleanup() {
        Ok(_) => ()
        Err(issue) => return Err(CommandStoreOperation(issue))
      }
    Err(issue) => return Err(CommandStoreOperation(issue))
  }
  if row.destination_pending() || business.active {
    match business.enter_children_cleanup(host) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let closed = row.close_destination_in_entered_scope()
    let returned = host.leave_domain_retained_execution(execution)
    if returned is Ok(_) {
      business.active = false
    }
    match (closed, returned) {
      (Err(issue), _) => return Err(issue)
      (Ok(_), Err(issue)) => return Err(CommandRetainedExecution(issue))
      (Ok(_), Ok(_)) => ()
    }
  }
  match row.close_content_in_original_store(terminal=true) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if row.dispatch_custody is FileStoreDispositionPending(_) {
    // Physical ACKs retire only their original descriptors. The caller
    // retains the dispatch, Content, target, capacity and transfer result
    // when the durable disposition has no acknowledgment.
    return Err(CommandBusinessChildren)
  }
  if row.capacity is Some(capacity) {
    guard work.ledger is Some(ledger) else {
      return Err(CommandBusinessChildren)
    }
    match @initial_resources.settle_capacity(ledger, capacity) {
      Ok(_) => row.capacity = None
      Err(issue) => return Err(CommandSavedFileResource(issue))
    }
  }
  work.file_store_row = None
  Ok(())
}
