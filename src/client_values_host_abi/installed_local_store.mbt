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
  root_primitives : @local_filesystem.LocalRootPrimitives,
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
    let writer_lender = if execution is Some(_) {
      journal.waiting_model_publication_store()
    } else {
      None
    }
    let routed = @installed_host.prepare_native_local_original_store_operation(
      journal,
      runtime,
      PinnedJournal,
      execution?,
    )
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
        preserve_abandoned_results=execution is None,
        root_ownership=Some({ device: root.device, inode: root.inode, }),
        root_primitives~,
        writer_lender?,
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
  self.close_payload_store().bind(_ => self.close_operation())
}

///|
fn InstalledLocalStoreAccess::close_payload_store(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  @installed_host.close_original_local_values_store(
    self.failure,
    self.store,
    () => self.failure = None,
    () => self.store = None,
  ).map_err(issue => Store(issue))
}

///|
fn InstalledLocalStoreAccess::close_operation(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  guard self.operation is Some(operation) else { return Ok(()) }
  operation
  .retry_scope_cleanup()
  .bind(_ => operation.close_checked())
  .map_err(issue => StoreOperation(issue))
  .map(_ => self.operation = None)
}

///|
// The Store's physical cleanup must run after the Read callback that lent
// the Store, including when the recovery itself was refused.
fn[T] InstalledLocalRuntime::with_checkpoint_maintenance(
  self : Self,
  perform : (Ref[InstalledLocalSavedRead?]) -> Result[
    T,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let recovery = Ref(None)
  let reply = perform(recovery)
  match recovery.val {
    Some(read) => self.return_saved_read(read, reply)
    None => reply
  }
}

///|
fn InstalledLocalRuntime::recover_installed_checkpoint_reviews_in_original_read(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  bind_policy : () -> Result[
    @installed_host.NativeLocalRunPolicyBinding?,
    InstalledLocalRuntimeIssue,
  ],
  now : Double,
  recovery : Ref[InstalledLocalSavedRead?],
  configured_subject~ : (String, Bytes)? = None,
  waiting_only~ : Bool = false,
  selected~ : (
    @installed_host.NativeClientOriginalRunSelection,
    @installed_host.NativeLocalPolicyAuthority,
    () -> Bool,
  )? = None,
) -> Result[Bool, InstalledLocalRuntimeIssue] {
  // A connection may already have another Store borrower on this Host.
  // Recovery is opportunistic and returns only the Read it actually opened.
  if self.saved_read is Some(_) ||
    self.checkpoint_answer is Some(_) ||
    self.active_run_control_store() is Some(_) ||
    self.retained_carrier_cleanup() is Some(_) {
    return Ok(false)
  }
  let due = match selected {
    Some((run, _, _)) =>
      journal.has_expired_waiting_checkpoint_in_original_read(
        run,
        now.to_int64(),
      )
    None => journal.has_checkpoint_review_holdings_in_original_read()
  }
  due
  .map_err(issue => Adoption(issue))
  .bind(has_reviews => {
    if !has_reviews {
      return Ok(false)
    }
    bind_policy().bind(policy => {
      guard policy is Some(policy) else { return Ok(false) }
      guard policy.sdk_publication_store() is Some(installation) else {
        return Err(Adoption(CustodyLost))
      }
      let read : InstalledLocalSavedRead = {
        connection: None,
        publication_store: local_store_access(),
        running: true,
        terminal: None,
        metadata: None,
      }
      self.saved_read = Some(read)
      recovery.val = Some(read)
      read.publication_store
      .open(runtime, journal, installation, self.root_primitives)
      .map_err(issue => Submission(issue))
      .bind(store => {
        match selected {
          Some((run, authority, current_peer)) =>
            journal
            .recover_selected_expired_review_in_original_read(
              store,
              installation.namespace_id,
              run,
              policy,
              authority,
              now.to_int64(),
              current_peer,
            )
            .map_err(issue => Adoption(issue))
          None => {
            journal.recover_unselected_expired_reviews_in_original_read(
              store,
              installation.namespace_id,
              now.to_int64(),
              model_policy=Some(policy),
              pending_effect=read.publication_store.operation.map(operation => {
                (operation, configured_subject)
              }),
              waiting_only~,
            )
            Ok(false)
          }
        }
      })
    })
  })
}
