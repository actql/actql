///|
priv struct InstalledLocalStoreAccess {
  mut operation : @installed_host.NativeLocalStoreOperation?
  mut store : @local_store.Store?
  mut failure : @local_store.NativePublicationStoreOpenFailure?
}

///|
fn local_store_access() -> InstalledLocalStoreAccess {
  { operation: None, store: None, failure: None, }
}

///|
fn InstalledLocalStoreAccess::open(
  self : Self,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  installation : @client.ClientLocalRunInstallationData,
  root_opener : @local_filesystem.LocalRootOpener,
  execution? : @installed_arena.InstalledArenaRetainedExecution,
) -> Result[@local_store.Store, InstalledLocalSubmissionIssue] {
  try {
    let root = require_installed_local_submission(
      journal
      .managed_root_original_in_original_read()
      .map_err(issue => Journal(issue)),
    )
    let parent = require_installed_local_submission(
      journal
      .managed_root_path_in_original_read()
      .map_err(issue => Journal(issue)),
    )
    guard root is Some(root) &&
      parent is Some(parent) &&
      installation.store_name ==
      @host.client_local_publication_results_directory() &&
      root.path == parent + "/" + installation.store_name else {
      return Err(Configuration)
    }
    let routed = match execution {
      Some(execution) =>
        @installed_host.prepare_native_local_pinned_store_operation(
          journal, execution, runtime,
        )
      None =>
        @installed_host.prepare_native_local_pinned_observation_operation(
          journal, runtime,
        )
    }
    let operation = require_installed_local_submission(
      routed.map_err(issue => StoreOperation(issue)),
    )
    self.operation = Some(operation)
    require_installed_local_submission(
      operation.activate().map_err(issue => StoreOperation(issue)),
    )
    let original = require_installed_local_submission(
      operation.sqlite_original().map_err(issue => StoreOperation(issue)),
    )
    let combined = require_installed_local_submission(
      operation
      .combined_journal_original()
      .map_err(issue => StoreOperation(issue)),
    )
    match
      @local_store.open_original_local_store_with_custody(
        CombinedJournal(combined),
        Some(original),
        root.path,
        installation.store_authority_cid,
        installation.store_capacity_bytes,
        installation.store_objects,
        installation.store_record_bytes,
        existing=true,
        root_ownership=Some({ device: root.device, inode: root.inode, }),
        root_opener~,
      ) {
      Ok(store) => {
        self.store = Some(store)
        Ok(store)
      }
      Err(RefusedBeforeAcquisition(issue)) => Err(Store(issue))
      Err(CleanupRequired(failure)) => {
        self.failure = Some(failure)
        Err(Store(failure.issue()))
      }
    }
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalStoreAccess::close(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  try {
    if self.failure is Some(failure) {
      require_installed_local_submission(
        failure.retry_cleanup().map_err(issue => Store(issue)),
      )
      self.failure = None
    }
    if self.store is Some(store) {
      let closed = require_installed_local_submission(
        store.close().map_err(issue => Store(issue)),
      )
      if !closed {
        return Err(Store(CleanupPending))
      }
      self.store = None
    }
    if self.operation is Some(operation) {
      require_installed_local_submission(
        operation.retry_scope_cleanup().map_err(issue => StoreOperation(issue)),
      )
      require_installed_local_submission(
        operation.close_checked().map_err(issue => StoreOperation(issue)),
      )
      self.operation = None
    }
    Ok(())
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}
