///|
/// A repeated write for this same Submission may finish its cancelled save
/// after obtaining the original Store's writer lock. This does no Run start,
/// Source acquisition or preparation of a replacement attempt.
fn LocalCommandBusinessPreparation::recover_cancelled_submission_save(
  self : Self,
  settings : LocalHostSettings,
  library : @local_sqlite.Library,
  reference : @local_host.NativeClientSubmissionReference,
  admission : @local_host.NativeClientSubmittedRunAdmission,
) -> String? raise ClientStop {
  guard @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) &&
    @run_host.prepared_client_composed_infer_count(prepared) == Some(0) else {
    return None
  }
  let capture = self.capture
  guard capture.admit_run_read_in_original_read(
      settings.principal,
      settings.connection,
    )
    is Ok(authority) else {
    return None
  }
  let request = @local_host.native_client_submitted_run_request(admission)
  let recovery = local_host_result(
    capture.select_cancelled_save_recovery_in_original_read(
      authority, reference, request,
    ),
  )
  guard recovery is Some(definition) else { return None }
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunInstallationRequired")
  })
  let run = self.configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let store = self.open_store(library, managed, run)
  let publisher = self
    .bind_original_publisher(operation, settings, request, definition, store)
    .unwrap_or_else(() => stop("LocalPublisherAuthorityUnavailable"))
  let saved = capture
    .retain_recovered_cancelled_save_in_original_read(
      publisher,
      reference,
      prepared,
      local_utc_now(),
    )
    .unwrap_or_else(() => stop("LocalCancellationNeedsReconciliation"))
  Some(saved.wire())
}

///|
/// The existing reconcile command can settle a cancelled Result save before
/// reading any approval or constructing a dispatch-capable continuation.
fn LocalCommandPreparationOriginal::reconcile_cancelled_effect_save(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  scope : String,
  namespace_id : String,
  definition_cid : String,
) -> String? raise ClientStop {
  let settings = configuration.settings
  guard capture.admit_run_read_in_original_read(
      settings.principal,
      settings.connection,
    )
    is Ok(authority) &&
    authority.run_read_scope() == scope else {
    return None
  }
  let recovery = local_host_result(
    capture.select_cancelled_effect_save_in_original_read(
      authority, definition_cid, namespace_id,
    ),
  )
  guard recovery is Some((original, names)) else { return None }
  guard self.host is Some(physical) &&
    self.pair is Some(pair) &&
    capture.original_host() is Some(host) &&
    self.run_observation is Some(observation) &&
    settings.run_file is Some(run_file) else {
    stop("LocalCancellationNeedsReconciliation")
  }
  let sqlite = physical
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCancellationNeedsReconciliation"))
  let store = self.open_captured_reference_store(
    host, capture, configuration, sqlite, namespace_id,
  )
  let publisher = host
    .bind_original_run_publisher(
      observation.operation,
      settings.principal,
      settings.connection,
      original.request(),
      original.definition(),
      run_file,
      store,
      journal_operation=Some(observation.operation),
    )
    .unwrap_or_else(() => stop("LocalPublisherAuthorityUnavailable"))
  let saved = capture
    .retain_recovered_cancelled_effect_save_in_original_read(
      publisher,
      original,
      names,
      local_utc_now(),
    )
    .unwrap_or_else(() => stop("LocalCancellationNeedsReconciliation"))
  Some(saved.wire())
}
