///|
let publication_store_lock_name : String = ".actql-publication.lock"

///|
/// The original Read closes its directory. The same flock descriptor stays
/// held until the Store takes it after independently verifying the directory.
struct NativePublicationStoreEntrance {
  path : String
  ownership : @filesystem.NativeFileOwnership
  mut held : @filesystem.Lock?
}

///|
/// Use the adopted parent and the same file lock as the normal Store open.
/// The caller keeps the parent alive until all its children are returned.
pub fn reserve_native_publication_store_entrance(
  parent : @filesystem.Root,
  expected_parent : @filesystem.NativeFileOwnership,
  name : String,
  path : String,
  expected_root : @filesystem.NativeFileOwnership,
) -> Result[NativePublicationStoreEntrance, NativePublicationStoreOpenError] {
  guard parent.private_ownership() is Ok(actual) && actual == expected_parent else {
    return Err(RefusedBeforeAcquisition(StateCollision))
  }
  let root = match parent.open_child_with_custody(name) {
    Ok(root) => root
    Err(failure) =>
      return Err(
        CleanupRequired(
          store_open_failure(
            Filesystem(failure.issue()),
            failed_root=Some(failure),
          ),
        ),
      )
  }
  let ownership = match root.private_ownership() {
    Ok(value) => value
    Err(issue) =>
      return Err(
        CleanupRequired(store_open_failure(Filesystem(issue), root=Some(root))),
      )
  }
  guard ownership == expected_root else {
    return Err(
      CleanupRequired(store_open_failure(StateCollision, root=Some(root))),
    )
  }
  let lock = match root.acquire_lock_with_custody(publication_store_lock_name) {
    Ok(lock) => lock
    Err(failure) =>
      return Err(
        CleanupRequired(
          store_open_failure(
            Filesystem(failure.issue()),
            root=Some(root),
            failed_lock=Some(failure),
          ),
        ),
      )
  }
  match root.close() {
    Ok(_) => Ok({ path, ownership, held: Some(lock), })
    Err(issue) =>
      Err(
        CleanupRequired(
          store_open_failure(
            Filesystem(issue),
            root=Some(root),
            lock=Some(lock),
          ),
        ),
      )
  }
}

///|
fn NativePublicationStoreEntrance::take(
  self : Self,
  root : @filesystem.Root,
  path : String,
  ownership : @filesystem.NativeFileOwnership?,
) -> Result[@filesystem.Lock, NativePublicationStoreIssue] {
  guard self.held is Some(lock) &&
    path == self.path &&
    ownership == Some(self.ownership) &&
    root.private_ownership() is Ok(actual) &&
    actual == self.ownership else {
    return Err(StateCollision)
  }
  self.held = None
  Ok(lock)
}

///|
pub fn NativePublicationStoreEntrance::close(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.held is Some(lock) else { return Ok(()) }
  lock
  .close_checked()
  .map_err(issue => Filesystem(issue))
  .map(_ => self.held = None)
}
