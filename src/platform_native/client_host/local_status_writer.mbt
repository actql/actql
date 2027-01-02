///|
fn NativeClientRunRecord::initial_compute_claimed(self : Self) -> Bool {
  self.dispatch_reserved &&
  self.physical_start_claimed &&
  self.checkpoint is None &&
  self.effect_material_originals is None
}

///|
/// Checkpoints, Effects and saved task materials have their own recovery
/// proofs. An ordinary started Run has no observation until its first outcome.
/// A cancellation request does not resolve an interrupted physical write.
fn NativeClientRunRecord::unobserved_compute_start(
  self : Self,
  submission : NativeClientSubmittedIntentRecord,
) -> Bool {
  self.initial_compute_claimed() &&
  self.debug_park is None &&
  self.task_materials_cid is None &&
  self.publication_binding is Some(_) &&
  submission.run_state_original is None &&
  submission.run_state_observation == Some((0L, None))
}

///|
fn NativeLocalJournalCapture::return_status_writer(self : Self) -> Bool {
  guard self.status_writer_cleanup is Some(close) else { return true }
  guard close() else {
    self.read_operation_issue = Some(OriginalResourceScopePending)
    return false
  }
  self.status_writer_cleanup = None
  true
}

///|
priv enum NativeSavedRunStartObservation {
  ObserveSavedStart
  ConfirmUnownedStart
}

///|
fn[T] NativeLocalJournalCapture::with_saved_run_start_observation(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  observe : (NativeSavedRunStartObservation, (Bool) -> Unit) -> Result[
    Result[T, NativeClientSavedRunStateIssue],
    NativeLocalAdoptionIssue,
  ],
) -> Result[Result[T, NativeClientSavedRunStateIssue], NativeLocalAdoptionIssue] {
  let candidate = Ref(false)
  let prior = observe(ObserveSavedStart, value => candidate.val = value)
  guard candidate.val && prior is Ok(Ok(_)) else { return prior }
  self.observe_unowned_start(authority, prior, () => {
    observe(ConfirmUnownedStart, _ => ())
  })
}

///|
/// A new connection or a lost client cannot establish that the executing
/// Host has gone away. Take the original nonblocking Store entrance, then
/// read a fresh snapshot while it excludes a concurrent publication. Leave
/// all payloads and claims with their existing owners.
fn[T] NativeLocalJournalCapture::observe_unowned_start(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  prior : Result[T, NativeLocalAdoptionIssue],
  observe : () -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  guard self.session.canonical_journal is Some(_) &&
    self.session.settings.managed is Some(managed) &&
    self.original_resources is Some(resources) &&
    resources.store_operation is None &&
    resources.combined_store_operation is None &&
    resources.waiting_model_controls.is_empty() else {
    return prior
  }
  guard self.status_writer_cleanup is None &&
    authority.current_in_original_run_read(self) &&
    self.publication_parent_in_original_read() is Ok(parent) else {
    return Err(CustodyLost)
  }
  let name = @host.client_local_publication_results_directory()
  guard managed.path == self.session.parent_path + "/" + name else {
    return Err(CustodyLost)
  }
  let result = match
    @publication_store.reserve_native_publication_store_entrance(
      self.session.parent,
      parent,
      name,
      managed.path,
      managed.ownership,
    ) {
    Ok(entrance) => {
      self.status_writer_cleanup = Some(() => entrance.close() is Ok(_))
      if authority.current_in_original_run_read(self) {
        observe()
      } else {
        Err(CustodyLost)
      }
    }
    Err(CleanupRequired(failure)) => {
      self.status_writer_cleanup = Some(() => failure.retry_cleanup() is Ok(_))
      match failure.issue() {
        Filesystem(AdvisoryLockHeld | UnsupportedTarget) => prior
        _ => Err(CustodyLost)
      }
    }
    Err(RefusedBeforeAcquisition(_)) => Err(CustodyLost)
  }
  guard self.return_status_writer() else {
    return Err(OriginalResourceScopePending)
  }
  result
}
