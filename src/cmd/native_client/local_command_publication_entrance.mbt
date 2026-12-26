///|
fn local_cli_publication_work(
  operation : String,
  child : @argparse.Matches,
  public_run : Bool,
) -> Bool {
  public_run ||
  local_quick_query_requested(operation, child) ||
  ["approve", "reject", "reconcile", "upgrade-policy", "new-submission"].contains(
    operation,
  )
}

///|
fn local_retained_run_entrance(
  operation : String,
  child : @argparse.Matches,
) -> Bool raise ClientStop {
  (
    operation == local_run_original_operation() ||
    (operation == "start" && optional(child, "request-name") is Some(_))
  ) &&
  optional(child, "submission-ref-file") is Some(_) &&
  optional(child, "operation-attempt-id") is Some(_)
}

///|
/// Acquire the Store's existing lock before preparing or accepting a request.
/// Journal-only observation and short cancellation never enter this gate.
/// Saved Result readers use the existing Store and its delivery fence.
fn LocalCommandPreparationOriginal::prepare_publication_entrance(
  self : Self,
  managed : String,
  allow_journal_status~ : Bool = false,
) -> Unit raise ClientStop {
  let journal = self
    .command_journal()
    .unwrap_or_else(() => stop("LocalPublicationEntranceUnavailable"))
  let outcome = local_host_result(
    self.with_command_journal_read(journal, (_, _) => {
      try {
        ignore(
          self.reserve_publication_entrance_in_read(
            managed,
            allow_journal_status~,
          ),
        )
        Ok(())
      } catch {
        ClientStop(message) => Err(message)
      }
    }),
  )
  if outcome is Err(message) {
    stop(message)
  }
}

///|
fn LocalCommandPreparationOriginal::reserve_publication_entrance_in_read(
  self : Self,
  managed : String,
  allow_journal_status~ : Bool = false,
) -> Bool raise ClientStop {
  guard self.publication_entrance_parent is None &&
    self.publication_entrance_parent_failure is None &&
    self.publication_entrance is None &&
    self.publication_entrance_failure is None else {
    stop("LocalPublicationEntranceUnavailable")
  }
  let name = @run_host.client_local_publication_results_directory()
  let expected_parent = self
    .canonical_publication_parent(name)
    .unwrap_or_else(() => stop("LocalPublicationOriginalLocationChanged"))
  let expected_managed = self.expected_publication_root()
  let path = managed + "/" + name
  guard expected_managed.path == path else {
    stop("LocalPublicationOriginalLocationChanged")
  }
  let parent = match
    @local_filesystem.open_root_in_current_read_context_with_custody(
      managed,
      self.profile.diagnostic_ceiling,
      private_root=true,
    ) {
    Ok(parent) => parent
    Err(failure) => {
      self.publication_entrance_parent_failure = Some(failure)
      stop("LocalManagedRootCleanupPending")
    }
  }
  self.publication_entrance_parent = Some(parent)
  match
    @local_store.reserve_native_publication_store_entrance(
      parent,
      expected_parent,
      name,
      path,
      { device: expected_managed.device, inode: expected_managed.inode, },
    ) {
    Ok(entrance) => {
      self.publication_entrance = Some(entrance)
      parent
      .close()
      .unwrap_or_else(() => stop("LocalManagedRootCleanupPending"))
      self.publication_entrance_parent = None
      true
    }
    Err(RefusedBeforeAcquisition(_)) =>
      stop("LocalPublicationOriginalLocationChanged")
    Err(CleanupRequired(failure)) => {
      self.publication_entrance_failure = Some(failure)
      match failure.issue() {
        Filesystem(@local_filesystem.AdvisoryLockHeld) if allow_journal_status => {
          // The adopted directory already matched. A status may use the
          // authenticated Journal after returning both failed-open children.
          failure
          .retry_cleanup()
          .unwrap_or_else(() => stop("LocalPublicationEntranceUnavailable"))
          self.publication_entrance_failure = None
          parent
          .close()
          .unwrap_or_else(() => stop("LocalManagedRootCleanupPending"))
          self.publication_entrance_parent = None
          false
        }
        Filesystem(@local_filesystem.AdvisoryLockHeld) =>
          stop("LocalPublicationStoreLockUnavailable")
        _ => stop("LocalPublicationEntranceUnavailable")
      }
    }
  }
}

///|
fn LocalCommandPreparationOriginal::close_publication_entrance(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  try {
    if self.publication_entrance is Some(entrance) {
      command_preparation_value(
        entrance.close().map_err(issue => CommandBusinessStore(issue)),
      )
      self.publication_entrance = None
    }
    if self.publication_entrance_failure is Some(failure) {
      command_preparation_value(
        failure.retry_cleanup().map_err(issue => CommandBusinessStore(issue)),
      )
      self.publication_entrance_failure = None
    }
    if self.publication_entrance_parent is Some(parent) {
      command_preparation_value(
        parent.close().map_err(issue => CommandFilesystemCleanup(issue)),
      )
      self.publication_entrance_parent = None
    }
    if self.publication_entrance_parent_failure is Some(failure) {
      command_preparation_value(
        failure
        .retry_cleanup()
        .map_err(issue => CommandFilesystemCleanup(issue)),
      )
      self.publication_entrance_parent_failure = None
    }
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => Err(issue)
  }
}
