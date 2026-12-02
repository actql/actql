///|
fn canonical_store_file(
  root : @filesystem.Root,
  lock : @filesystem.Lock,
  name : String,
  existing_only : Bool,
) -> Result[
  (@filesystem.NativeFileOwnership, Bool),
  NativePublicationStoreOpenFailure,
] {
  match root.inspect_generation(name) {
    Ok(Some(file)) =>
      return Ok(({ device: file.device, inode: file.inode, }, true))
    Err(issue) =>
      return Err(
        store_open_failure(Filesystem(issue), root=Some(root), lock=Some(lock)),
      )
    Ok(None) => ()
  }
  if existing_only {
    return Err(
      store_open_failure(
        Database(@sqlite.NotFound),
        root=Some(root),
        lock=Some(lock),
      ),
    )
  }
  // A fresh database starts only at an exclusively obtained empty file.
  // Orphaned sidecars must stay with their earlier preparation.
  for suffix in ["-wal", "-shm", "-journal"] {
    match root.inspect_generation(name + suffix) {
      Ok(None) => ()
      Ok(Some(_)) =>
        return Err(
          store_open_failure(StateCollision, root=Some(root), lock=Some(lock)),
        )
      Err(issue) =>
        return Err(
          store_open_failure(
            Filesystem(issue),
            root=Some(root),
            lock=Some(lock),
          ),
        )
    }
  }
  let writer = match root.create_writer_with_custody(name + ".stage", 0L) {
    Ok(value) => value
    Err(failed) =>
      return Err(
        store_open_failure(
          Filesystem(failed.issue()),
          root=Some(root),
          lock=Some(lock),
          failed_initializer=Some(failed),
        ),
      )
  }
  match writer.seal(name) {
    Ok(file) => Ok(({ device: file.device, inode: file.inode, }, false))
    Err(issue) =>
      Err(
        store_open_failure(
          Filesystem(issue),
          root=Some(root),
          lock=Some(lock),
          initializer=Some(writer),
        ),
      )
  }
}

///|
fn open_canonical_store_database(
  library : @sqlite.Library,
  original : @sqlite.NativeStoreOperationOriginal,
  root : @filesystem.Root,
  lock : @filesystem.Lock,
  root_path : String,
  max_record_bytes : Int64,
  limits : NativePublicationSharedStorage,
  existing_only : Bool,
  expected_ownership : @filesystem.NativeFileOwnership?,
) -> Result[
  (@sqlite.Database, @filesystem.NativeFileOwnership),
  NativePublicationStoreOpenFailure,
] {
  let name = limits.database_name
  let path = root_path + "/" + name
  let (ownership, retained) = match
    canonical_store_file(root, lock, name, existing_only) {
    Ok(value) => value
    Err(failed) => return Err(failed)
  }
  if expected_ownership is Some(expected) &&
    (!retained || expected != ownership) {
    return Err(
      store_open_failure(StateCollision, root=Some(root), lock=Some(lock)),
    )
  }
  if retained {
    let inspection = match
      @journal.prepare_sqlite_publication_source_inspection(
        original,
        library,
        path,
        ownership,
        max_record_bytes,
        limits.snapshot_bytes,
      ) {
      Ok(value) => value
      Err(issue) =>
        return Err(
          store_open_failure(
            PublicationInspection(issue),
            root=Some(root),
            lock=Some(lock),
          ),
        )
    }
    if inspection.validate_publication_in_original(library, original)
      is Err(issue) {
      return Err(
        store_open_failure(
          PublicationInspection(issue),
          root=Some(root),
          lock=Some(lock),
          inspection=if inspection.pending() { Some(inspection) } else { None },
        ),
      )
    }
  }
  let database = match
    library.open_original_shared_publication_with_custody(
      original,
      path,
      ownership,
      max_record_bytes,
      limits.shared_wal_bytes,
      existing=retained,
    ) {
    Ok(value) => value
    Err(failure) =>
      return Err(
        store_open_failure(
          Database(failure.issue()),
          root=Some(root),
          lock=Some(lock),
          failed_database=Some(failure),
        ),
      )
  }
  match qualify_canonical_store_database(database, retained) {
    Ok(_) => Ok((database, ownership))
    Err(issue) =>
      Err(
        store_open_failure(
          issue,
          root=Some(root),
          lock=Some(lock),
          database=Some(database),
        ),
      )
  }
}

///|
fn qualify_canonical_store_database(
  database : @sqlite.Database,
  retained : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  if retained {
    if database.begin_deferred() is Err(issue) {
      return Err(Database(issue))
    }
    let observed = database
      .read_data_version()
      .bind(_ => database.read_local_publication_catalog())
    let stopped = database.rollback_journal_write()
    return match stopped {
      Ok(_) => observed.map(_ => ()).map_err(issue => Database(issue))
      Err(stop) =>
        Err(
          OperationCleanup(
            match observed {
              Ok(_) => None
              Err(issue) => Some(Database(issue))
            },
            Database(native_payload_stop_issue(stop)),
          ),
        )
    }
  }
  initialize_canonical_publication_catalog(database)
}

///|
/// Commit the generated first Publication schema and zero usage exactly once.
pub fn initialize_canonical_publication_catalog(
  database : @sqlite.Database,
) -> Result[Unit, NativePublicationStoreIssue] {
  if database.begin_journal_write() is Err(failure) {
    return Err(Database(failure.issue))
  }
  if database.initialize_local_publication_catalog() is Err(issue) {
    return match database.rollback_journal_write() {
      Ok(_) => Err(Database(issue))
      Err(stop) =>
        Err(
          OperationCleanup(
            Some(Database(issue)),
            Database(native_payload_stop_issue(stop)),
          ),
        )
    }
  }
  database
  .commit_journal_write()
  .map_err(failure => PublicationInitialization(failure))
}
