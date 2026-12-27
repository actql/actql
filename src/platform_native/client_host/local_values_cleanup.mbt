///|
pub(all) enum NativeLocalValuesCleanupIssue {
  Pending
  Cancellation(
    @native_publication.NativeCapturedRunPublicationCancellationIssue,
  )
  Store(@publication_store.NativePublicationStoreIssue)
  Journal(NativeLocalAdoptionIssue)
}

///|
/// Retire the original private publication children. When a COMMIT reply is
/// lost, hand durable staging to the next writer or keep the original pending.
pub fn close_original_local_values_publication(
  pending : @native_publication.NativePreparedCapturedRunPublication?,
  receipt_known : Bool,
  preparation_failure : NativeClientValuesPublicationIssue?,
  store : @publication_store.Store?,
  contexts : Array[@native_publication.NativeCapturedResultPublicationContext]?,
  operation~ : NativeLocalStoreOperation?,
) -> Result[Unit, NativeLocalValuesCleanupIssue] {
  if pending is Some(original) {
    if original.local_commit_requires_reconciliation() {
      if !(store is Some(store) &&
        original.defer_unconfirmed_local_cleanup(store)) {
        return Err(Pending)
      }
    } else if !receipt_known {
      match original.cancel() {
        Ok(true) => ()
        Ok(false) => return Err(Pending)
        Err(issue) => return Err(Cancellation(issue))
      }
    }
  }
  guard preparation_failure is Some(Publication(PrepareCleanup(_, failures))) else {
    return Ok(())
  }
  let reclaim = fn() -> Result[Unit, NativeLocalValuesCleanupIssue] {
    for failure in failures {
      if failure.return_writer is Some(return_writer) {
        if !return_writer() {
          return Err(Pending)
        }
        continue
      }
      guard store is Some(store) &&
        contexts is Some(contexts) &&
        contexts.get(failure.result) is Some(context) else {
        return Err(Pending)
      }
      if store.reclaim_payload(context.material_generation_cid) is Err(issue) {
        return Err(Store(issue))
      }
    }
    Ok(())
  }
  if pending is None &&
    operation is Some(operation) &&
    failures.any(failure => failure.return_writer is Some(_)) {
    let receiver = operation.receiver
    let capture = receiver.capture
    // An idle Store flight would need to borrow the same Journal to audit
    // itself during entry. Give the pending writer the original Read first.
    if receiver.ready &&
      !receiver.closing &&
      !capture.read_operation.is_entered() {
      return capture
        .with_original_read(_ => reclaim())
        .map_err(issue => NativeLocalValuesCleanupIssue::Journal(issue))
        .bind(result => result)
    }
  }
  reclaim()
}

///|
/// Return the physical generation according to its original Save receipt.
pub fn return_terminal_content_generation(
  custody : @publication_store.CapturedContentCustody,
  published : Bool,
) -> Result[Unit, NativeLocalValuesCleanupIssue] {
  let returned = if published {
    custody.finish_published_generated()
  } else {
    custody.abandon_unpublished_generated()
  }
  match returned {
    Ok(true) => Ok(())
    Ok(false) => Err(Pending)
    Err(issue) => Err(Store(issue))
  }
}

///|
/// Finish the live publication before execution and Request retirement. The
/// Store is last because those children may still own its original scope.
pub fn[E] close_original_local_values_children(
  publication : () -> Result[Unit, E],
  work : () -> Result[Unit, E],
  request : () -> Result[Unit, E],
  store : () -> Result[Unit, E],
  operation~ : NativeLocalStoreOperation?,
  refuse_stop~ : (NativeLocalAdoptionIssue) -> E,
  observe_published_stop~ : ((NativeStoppedPublishedRun) -> Unit)? = None,
  after_store~ : () -> Result[Unit, E] = () => Ok(()),
) -> Result[Unit, E] {
  publication()
  .bind(_ => work())
  .bind(_ => request())
  .bind(_ => {
    match operation {
      None => Ok(())
      Some(original) =>
        original
        .finish_pending_run_stop(observe_published_stop)
        .map_err(refuse_stop)
    }
  })
  .bind(_ => {
    let observation = match operation {
      None => Ok(())
      Some(original) =>
        original
        .finish_model_values_stop_after_return(
          observe_published_stop,
          after_store_return=false,
        )
        .map_err(refuse_stop)
    }
    // Store return still runs after a stop refusal. Keep the earlier cause.
    let returned = store()
      .bind(_ => {
        match operation {
          None => Ok(())
          Some(original) =>
            original
            .finish_model_values_stop_after_return(
              observe_published_stop,
              after_store_return=true,
            )
            .map_err(refuse_stop)
        }
      })
      .bind(_ => after_store())
    observation.bind(_ => returned)
  })
}

///|
fn NativeLocalStoreOperation::finish_pending_run_stop(
  self : Self,
  observe : ((NativeStoppedPublishedRun) -> Unit)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let receiver = self.receiver
  guard receiver.run_stop_after_return is Some(retain) else { return Ok(()) }
  match self.with_returned_business_stop_read(retain) {
    Ok(stopped) => {
      receiver.run_stop_after_return = None
      if stopped is Some(stopped) && observe is Some(present) {
        present(stopped)
      }
      Ok(())
    }
    Err(Journal(AuthorizationDenied)) => {
      receiver.run_stop_after_return = None
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
// Lend the still-bound Journal only to a pending stop observation. Request
// retirement can stop the Read before the execution owner begins closing.
// Require the original physical frame to have returned in either order.
fn[T] NativeLocalStoreOperation::with_returned_business_stop_read(
  self : Self,
  observe : () -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  let receiver = self.receiver
  guard !receiver.returned_business_stop_read else {
    return Err(OriginalResourceScopePending)
  }
  if receiver.domain is StoreBusinessDomain(execution) &&
    receiver.original is Some(original) {
    guard !receiver.capture.read_operation.is_entered() &&
      original.host.confirm_domain_retained_execution_returned(execution)
      is Ok(_) else {
      return Err(OriginalResourceScopePending)
    }
    match self.pending_scope() {
      Ok(false) => ()
      Ok(true) => return Err(OriginalResourceScopePending)
      Err(issue) => return Err(journal_store_operation_issue(issue))
    }
    receiver.returned_business_stop_read = true
  }
  defer {
    receiver.returned_business_stop_read = false
  }
  observe()
}

///|
/// Return Source and Values work before a deferred terminal Write uses the
/// same Store. The caller supplies the physical execution entry and return.
pub fn[E] close_original_local_run_work(
  resident : NativeLocalResidentSourceRun,
  file : NativeLocalFileRun,
  work : NativeClientValuesWork?,
  failure : NativeClientValuesWorkFailure?,
  work_closed : () -> Unit,
  failure_closed : () -> Unit,
  enter_cleanup : () -> Result[Unit, E],
  return_execution : (Bool) -> Result[Unit, E],
  pending : E,
) -> Result[Unit, E] {
  let live = resident.has_work() ||
    file.has_work() ||
    work is Some(_) ||
    failure is Some(_)
  if live && enter_cleanup() is Err(issue) {
    return Err(issue)
  }
  if !resident.close_work() ||
    !file.close_work() ||
    !close_original_local_values_work(
      work, failure, work_closed, failure_closed,
    ) {
    return Err(pending)
  }
  let source_failure = original_local_source_failure_pending(resident, file)
  if return_execution(source_failure) is Err(issue) {
    return Err(issue)
  }
  if finish_original_local_source_failure(resident, file) {
    Ok(())
  } else {
    Err(pending)
  }
}

///|
/// Keep each live original until its own close acknowledges it.
fn close_original_local_values_work(
  work : NativeClientValuesWork?,
  failure : NativeClientValuesWorkFailure?,
  work_closed : () -> Unit,
  failure_closed : () -> Unit,
) -> Bool {
  if work is Some(work) {
    if !work.close() {
      return false
    }
    work_closed()
  }
  if failure is Some(failure) {
    if !failure.close() {
      return false
    }
    failure_closed()
  }
  true
}

///|
pub fn close_original_local_values_store(
  failure : @publication_store.NativePublicationStoreOpenFailure?,
  store : @publication_store.Store?,
  failure_closed : () -> Unit,
  store_closed : () -> Unit,
) -> Result[Unit, @publication_store.NativePublicationStoreIssue] {
  if failure is Some(failure) {
    if failure.retry_cleanup() is Err(issue) {
      return Err(issue)
    }
    failure_closed()
  }
  if store is Some(store) {
    if store.close() is Err(issue) {
      return Err(issue)
    }
    store_closed()
  }
  Ok(())
}

///|
pub(all) enum NativeLocalValuesRequestCleanupIssue {
  Managed(@local.ClientInstalledManagedRunIssue)
  Preparation(@local.ClientRequestPreparationIssue)
}

///|
/// A managed Run owns the original Request after transfer. An untransferred
/// Request retires its own payload instead. Stop the original under its
/// retained execution before the caller observes physical retirement.
pub fn[I] retire_original_local_values_request_payload(
  managed : @local.ClientInstalledManagedRun?,
  parent : @local.ClientRequestPreparation[I]?,
) -> Result[Unit, NativeLocalValuesRequestCleanupIssue] {
  match (managed, parent) {
    (Some(run), _) =>
      @local.retire_installed_managed_run(run).map_err(issue => Managed(issue))
    (None, Some(original)) =>
      @local.retire_backed_request_preparation_payload(original).map_err(issue => {
        Preparation(issue)
      })
    (None, None) => Ok(())
  }
}

///|
/// Retain the managed Run for cleanup after its physical execution returns.
pub fn[I] close_original_local_values_request_payload(
  managed : @local.ClientInstalledManagedRun?,
  parent : @local.ClientRequestPreparation[I]?,
  release_managed : () -> Unit,
) -> Result[Unit, @local.ClientRequestPreparationIssue] {
  match retire_original_local_values_request_payload(managed, parent) {
    Ok(_) => release_managed()
    Err(Managed(_)) => ()
    Err(Preparation(issue)) => return Err(issue)
  }
  Ok(())
}
