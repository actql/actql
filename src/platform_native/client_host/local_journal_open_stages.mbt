///|
fn NativeLocalAdoptionSession::prepare_journal_marker(
  self : NativeLocalAdoptionSession,
  ownership : @filesystem.NativeFileOwnership,
  adoption_body : Bytes,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  self
  .observe_journal_marker(ownership, adoption_body)
  .map(marker => marker is None)
}

///|
// Physical Read stage only. The marker and original body select whether the
// following SQLite stage must inspect retained state; this Bool issues nothing.
fn NativeLocalAdoptionSession::observe_journal_marker(
  self : NativeLocalAdoptionSession,
  ownership : @filesystem.NativeFileOwnership,
  adoption_body : Bytes,
) -> Result[Bytes?, NativeLocalAdoptionIssue] {
  let marker = match self.root.inspect_generation("journal-initializing.json") {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  match marker {
    None if self.existing_only => return Err(CustodyLost)
    None => {
      guard self.root.inspect_generation(self.journal_filename())
        is Ok(Some(file)) &&
        file.device == ownership.device &&
        file.inode == ownership.inode &&
        file.size == 0L else {
        return Err(CustodyLost)
      }
      match
        local_adoption_write(
          self.root,
          "journal-initializing.json",
          adoption_body,
        ) {
        Ok(_) => Ok(None)
        Err(issue) => Err(issue)
      }
    }
    Some(_) => {
      let (body, _) = match
        local_adoption_read(self.root, "journal-initializing.json", 8192L) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if body != adoption_body {
        return Err(CustodyLost)
      }
      Ok(Some(body))
    }
  }
}

///|
// The same state directory lease already covers this child. Accept only
// its first, empty publication filename; an orphan sidecar is ambiguous.
fn NativeLocalAdoptionSession::prepare_sdk_publication_file(
  self : NativeLocalAdoptionSession,
) -> Result[(String, @filesystem.NativeFileOwnership), NativeLocalAdoptionIssue] {
  guard self.sdk_initialization &&
    self.settings.managed is Some(managed) &&
    managed.root.private_ownership() is Ok(current) &&
    current == managed.ownership &&
    self.parent.inspect_directory(
      @host.client_local_publication_results_directory(),
    )
    is Ok(Some(current_child)) &&
    current_child == managed.ownership else {
    return Err(CustodyLost)
  }
  let name = @host.client_local_publication_database_filename()
  for
    candidate in [
      name,
      name + "-wal",
      name + "-shm",
      name + "-journal",
      "publication-format.json",
    ] {
    match managed.root.inspect_generation(candidate) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(AmbiguousInitialization)
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  local_adoption_write(managed.root, name, b"")
  .map_err(issue => self.retain_read_issue(issue))
  .map(file => {
    (managed.path + "/" + name, { device: file.device, inode: file.inode, })
  })
}

///|
// Retain a failed physical DB in the same open capture. An unknown COMMIT,
// unacknowledged close, or failed HostSqlite return cannot start the Journal.
fn NativeLocalJournalCapture::initialize_sdk_publication(
  self : NativeLocalJournalCapture,
  original : NativeLocalJournalOriginalResources,
  library : @sqlite.Library,
  path : String,
  ownership : @filesystem.NativeFileOwnership,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let shared_wal_bytes = match
    original.host.select_local_host_publication_shared_wal(original.pair) {
    Ok(value) => value
    Err(issue) => return Err(OriginalResources(issue))
  }
  let initialized = original.stage(@arena.HostSqlite, fn() {
    let database = match
      library.open_owned_publication_bootstrap_with_custody(
        path, ownership, 131072L, shared_wal_bytes,
      ) {
      Ok(value) => value
      Err(failure) => {
        self.opening_physical_failure = Some(failure)
        return Err(Physical(failure.issue()))
      }
    }
    self.opening_database = Some(database)
    let initialized = @publication_store.initialize_canonical_publication_catalog(
      database,
    ).map_err(issue => PublicationBootstrap(issue))
    match database.close_checked() {
      Ok(_) => {
        self.opening_database = None
        initialized
      }
      Err(issue) =>
        match initialized {
          Err(primary) => Err(primary)
          Ok(_) => Err(Physical(issue))
        }
    }
  })
  initialized.map(_ => {
    self.initial_publication = Some({
      ownership,
      retained_wal_bytes: Some(shared_wal_bytes),
    })
  })
}

///|
// Ordinary open validates installation and issuance anchors. Target operations
// admit their own originals; whole-history audits are explicit operations.
fn NativeLocalAdoptionSession::bind_journal_sqlite_originals(
  self : NativeLocalAdoptionSession,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  adoption_body : Bytes,
  first : Bool,
  initial : NativeLocalInitialSigningCapture?,
  ttl_ms : Double,
  max_records : Int,
  reads? : NativeClientJournalReadAccess? = None,
  bootstrap? : NativeClientJournalBootstrapAccess? = None,
  opening_ownership? : @filesystem.NativeFileOwnership? = None,
  canonical? : (
    NativeLocalJournalReadQueries,
    @host.ClientLocalJournalAdoptionSelection,
  )? = None,
  max_retained_intent_bytes? : Int64 = 67108864L,
) -> Result[
  (NativeClientEpochAuthority, NativeClientRunJournal),
  NativeLocalAdoptionIssue,
] {
  if canonical is Some((queries, selection)) {
    guard physical_equal(queries.database, database) &&
      reads is Some(_) &&
      (
        (first && selection is @host.InitializeOriginal(_)) ||
        (!first && selection is @host.ObserveRetainedOriginal(_))
      ) else {
      return Err(CustodyLost)
    }
  }
  let sdk_adoption = if self.sdk_initialization {
    guard first &&
      initial is None &&
      canonical is Some((_, @host.InitializeOriginal(row))) else {
      return Err(CustodyLost)
    }
    Some(row)
  } else {
    None
  }
  if first {
    // A scoped initializer must use the exact same private SQL routing view
    // for its first writes and the following retained-original audit.
    if reads is Some(original_reads) {
      guard bootstrap is Some(original_bootstrap) &&
        physical_equal(original_reads, original_bootstrap.reads) else {
        return Err(InvalidInput)
      }
    } else if bootstrap is Some(_) {
      return Err(InvalidInput)
    }
    match
      initialize_native_local_client_custody(
        database,
        crypto,
        adoption_body,
        settings=Some(self.settings),
        initial_signing=initial,
        bootstrap~,
        canonical_queries=canonical.map(value => value.0),
        sdk_adoption~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let observed = match canonical {
    Some((queries, selection)) =>
      queries.read_canonical_adoption(reads.unwrap(), selection)
    None => local_adoption_original_row(database, adoption_body, reads~)
  }
  let adoption = match observed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let epoch = match
    open_native_client_epoch_authority_with_reads(
      database,
      crypto,
      ttl_ms,
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Epoch(issue))
  }
  let journal = match
    open_native_client_run_journal_with_reads(
      database,
      max_records,
      reads~,
      max_retained_intent_bytes~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match
    client_journal_issuance_anchor(
      database,
      "client_submitted_intent_custody",
      max_records,
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  match journal.inspect_submitted_name_control(epoch, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  if opening_ownership is Some(ownership) {
    // This is captured DATA from the actual opening, not an Allow. Only a
    // command that opened inside its own read entry retains it; a later public
    // read entry clears it before observing current state again.
    journal.admitted_adoption = Some(
      @host.Observed(
        database,
        self.configuration,
        self.source_body,
        { key: adoption.key, body: adoption.body, revision: adoption.revision, },
        (ownership.device, ownership.inode),
      ),
    )
  }
  Ok((epoch, journal))
}

///|
fn NativeLocalAdoptionSession::select_canonical_journal(
  self : NativeLocalAdoptionSession,
  file : NativeLocalJournalFileOriginal,
  marker : Bytes?,
) -> Result[
  @host.ClientLocalJournalAdoptionSelection?,
  NativeLocalAdoptionIssue,
] {
  guard self.canonical_journal is Some(installation) else { return Ok(None) }
  guard self.root.inspect_generation("account.json") is Ok(Some(configuration)) else {
    return Err(CustodyLost)
  }
  let state = (self.root_ownership.device, self.root_ownership.inode)
  let database = file.database_generation
  let observation : @host.ClientLocalJournalBootstrapObservation = match
    marker {
    None => FirstFile((database.device, database.inode))
    Some(body) => RetainedMarker(body)
  }
  @host.select_client_local_journal_adoption(
    installation,
    state,
    (configuration.device, configuration.inode, configuration.size),
    (database.device, database.inode, database.size),
    file.configuration_custody,
    file.journal_custody,
    observation,
  )
  .map(selection => Some(selection))
  .map_err(_ => CustodyLost)
}
