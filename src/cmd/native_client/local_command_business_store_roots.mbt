///|
fn LocalCommandPreparationOriginal::canonical_publication_parent(
  self : LocalCommandPreparationOriginal,
  name : String,
) -> @local_filesystem.NativeFileOwnership? raise ClientStop {
  if self.native_storage.journal_shared_wal_bytes <= 0L {
    return None
  }
  guard name == @run_host.client_local_publication_results_directory() &&
    self.journal is Some(capture) else {
    stop("LocalPublicationOriginalLocationChanged")
  }
  match capture.publication_parent_in_original_read() {
    Ok(parent) => Some(parent)
    Err(issue) => {
      self.retain_primary(CommandAdoption(issue))
      stop("LocalPublicationOriginalLocationChanged")
    }
  }
}

///|
fn require_adopted_publication_parent(
  parent : @local_filesystem.Root,
  expected_parent : @local_filesystem.NativeFileOwnership?,
) -> Unit raise ClientStop {
  if expected_parent is Some(expected) &&
    !(parent.private_ownership() is Ok(actual) && actual == expected) {
    stop("LocalPublicationOriginalLocationChanged")
  }
}

///|
fn LocalCommandPreparationOriginal::canonical_publication_storage(
  self : LocalCommandPreparationOriginal,
  operation : @local_host.NativeLocalStoreOperation,
) -> @local_store.NativePublicationSharedStorage? raise ClientStop {
  guard self.native_storage.publication_snapshot_bytes is Some(snapshot) else {
    return None
  }
  let shared = match operation.select_publication_shared_wal() {
    Ok(value) if value == self.native_storage.publication_shared_wal_bytes =>
      value
    Ok(_) => stop("LocalPublicationOriginalStorageUnavailable")
    Err(issue) => {
      self.retain_primary(CommandStoreOperation(issue))
      stop("LocalPublicationOriginalStorageUnavailable")
    }
  }
  match
    @local_store.select_native_publication_shared_storage(snapshot, shared) {
    Ok(storage) => Some(storage)
    Err(issue) => {
      self.retain_primary(CommandBusinessStore(issue))
      stop("LocalPublicationOriginalStorageUnavailable")
    }
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_business_store_path(
  self : LocalCommandPreparationOriginal,
  managed : String,
  name : String,
  existing? : Bool = false,
  expected_managed? : @run_host.ClientLocalOriginalManagedRoot? = None,
) -> (String, @local_filesystem.NativeFileOwnership?) raise ClientStop {
  let business = self.business.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  let expected_parent = self.canonical_publication_parent(name)
  let parent = match
    @local_filesystem.open_private_root_in_current_read_context_with_custody(
      managed,
      self.profile.diagnostic_ceiling,
    ) {
    Ok(root) => {
      business.store_parent = Some(root)
      root
    }
    Err(failure) => {
      business.store_parent_failure = Some(failure)
      stop("LocalManagedRootCleanupPending")
    }
  }
  require_adopted_publication_parent(parent, expected_parent)
  if parent
    .inspect_directory(name)
    .unwrap_or_else(() => stop("LocalStoreCustodyUnavailable"))
    is None {
    if existing {
      stop("LocalOriginalStoreUnavailable")
    }
    parent
    .create_directory(name)
    .unwrap_or_else(() => stop("LocalStoreCustodyUnavailable"))
    |> ignore
  }
  let root = match parent.open_child_with_custody(name) {
    Ok(root) => {
      business.store_root = Some(root)
      root
    }
    Err(failure) => {
      business.store_root_failure = Some(failure)
      stop("LocalStoreRootCleanupPending")
    }
  }
  let ownership = root
    .private_ownership()
    .unwrap_or_else(() => stop("LocalStoreCustodyUnavailable"))
  let path = managed + "/" + name
  if expected_managed is Some(original) &&
    (
      expected_parent is None ||
      path != original.path ||
      ownership.device != original.device ||
      ownership.inode != original.inode
    ) {
    stop("LocalPublicationOriginalLocationChanged")
  }
  (path, expected_parent.map(_ => ownership))
}

///|
// Called after Store/DB return, while the parent still retains these aliases.
// Actual same-Read entry and return bracket child-before-parent descriptor
// cleanup. Even closed Root values stay retained until that return ACK.
fn LocalCommandPreparationOriginal::close_business_store_roots(
  self : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.business is Some(business) else { return Ok(()) }
  if business.store_parent is None &&
    business.store_parent_failure is None &&
    business.store_root is None &&
    business.store_root_failure is None {
    business.store_root_operation = None
    return Ok(())
  }
  guard business.store_root_operation is Some(bridge) &&
    business.store is None &&
    business.store_failure is None &&
    !self.journal_read_open &&
    !self.phase_open else {
    return Err(CommandBusinessChildren)
  }
  match bridge.enter_cleanup_work() {
    Err(issue) => return Err(CommandStoreOperation(StoreOperationSqlite(issue)))
    Ok(_) => ()
  }
  let closed = business.close_store_root_descriptors()
  if closed is Err(issue) {
    self.retain_primary(issue)
  }
  let returned = bridge.leave_store()
  match (closed, returned) {
    (Err(issue), _) => Err(issue)
    (Ok(_), Err(issue)) =>
      Err(CommandStoreOperation(StoreOperationSqlite(issue)))
    (Ok(_), Ok(_)) => {
      business.store_root_failure = None
      business.store_root = None
      business.store_parent_failure = None
      business.store_parent = None
      business.store_root_operation = None
      Ok(())
    }
  }
}

///|
fn LocalCommandBusinessOriginal::close_store_root_descriptors(
  self : LocalCommandBusinessOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.store_root_failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.store_root is Some(root) {
    match root.close() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.store_parent_failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.store_parent is Some(root) {
    match root.close() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  Ok(())
}
