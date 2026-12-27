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
// Ordinary open validates installation and issuance anchors. Target operations
// admit their own originals; whole-history audits are explicit operations.
fn NativeLocalAdoptionSession::bind_journal_sqlite_originals(
  self : NativeLocalAdoptionSession,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  selection : @host.ClientLocalJournalAdoptionSelection,
  initial : NativeLocalInitialSigningCapture?,
  ttl_ms : Double,
  max_records : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
  bootstrap~ : NativeClientJournalBootstrapAccess? = None,
  opening_ownership~ : @filesystem.NativeFileOwnership? = None,
  canonical_queries~ : NativeLocalJournalReadQueries? = None,
  adoption_marker~ : Bytes? = None,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[
  (NativeClientEpochAuthority, NativeClientRunJournal),
  NativeLocalAdoptionIssue,
] {
  if canonical_queries is Some(queries) {
    guard physical_equal(queries.database, database) && reads is Some(_) else {
      return Err(CustodyLost)
    }
  }
  if selection is @host.InitializeOriginal(first) {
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
    let funded_settings = match self.funded_journal_settings {
      None => None
      Some((environment, inventory)) => {
        guard canonical_queries is Some(_) &&
          self.settings.files
          .iter()
          .find_first(file => file.name == environment)
          is Some(environment) &&
          self.settings.files.iter().find_first(file => file.name == inventory)
          is Some(inventory) else {
          return Err(CustodyLost)
        }
        Some((environment, inventory))
      }
    }
    match
      initialize_native_local_client_custody(
        database,
        crypto,
        first,
        initialization=self.initialization,
        initial_signing=initial,
        bootstrap~,
        canonical_queries~,
        funded_settings~,
        adoption_marker~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let observed = match canonical_queries {
    Some(queries) => queries.read_canonical_adoption(reads.unwrap(), selection)
    None =>
      local_adoption_original_row(
        database,
        native_journal_adoption_row(selection).row.body,
        reads~,
      )
  }
  let adoption = match observed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if self.canonical_journal is Some(_) &&
    selection is @host.ObserveRetainedOriginal(_) {
    // Only Node can complete its evidence key initialization. Do not issue
    // an epoch or publish a Native connection to that unfinished root.
    let namespace_name = @host.CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE
    let key = @host.CLIENT_CONTENT_EVIDENCE_STARTUP_KEY
    let size = @host.CLIENT_CONTENT_EVIDENCE_STARTUP_BYTES.to_int64()
    let pending = match reads {
      None => database.read_with_body_limit(namespace_name, key, size)
      Some(original) if physical_equal(database, original.database) =>
        (original.read_bounded)(namespace_name, key, size)
      Some(_) => Err(@sqlite.Collision)
    }
    guard pending is Err(@sqlite.NotFound) else { return Err(CustodyLost) }
  }
  let epoch = match
    open_native_client_epoch_authority_with_reads(
      database,
      crypto,
      ttl_ms,
      reads~,
      profile=self.submission_epoch_profile(),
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
fn NativeLocalAdoptionSession::select_journal_adoption(
  self : NativeLocalAdoptionSession,
  file : NativeLocalJournalFileOriginal,
  marker : Bytes?,
) -> Result[@host.ClientLocalJournalAdoptionSelection, NativeLocalAdoptionIssue] {
  self.select_journal_adoption_with_custody(file, marker).map(value => value.0)
}

///|
fn NativeLocalAdoptionSession::select_journal_adoption_with_custody(
  self : NativeLocalAdoptionSession,
  file : NativeLocalJournalFileOriginal,
  marker : Bytes?,
  retry_empty_catalog~ : Bool = false,
) -> Result[
  (@host.ClientLocalJournalAdoptionSelection, String?),
  NativeLocalAdoptionIssue,
] {
  guard self.root.inspect_generation("account.json") is Ok(Some(configuration)) else {
    return Err(CustodyLost)
  }
  let state = (self.root_ownership.device, self.root_ownership.inode)
  let database = file.database_generation
  let observation : @host.ClientLocalJournalBootstrapObservation = match
    marker {
    None => FirstFile((database.device, database.inode))
    Some(body) if retry_empty_catalog => ExplicitRetryOfEmptyCatalog(body)
    Some(body) => RetainedMarker(body)
  }
  let configuration = (
    configuration.device,
    configuration.inode,
    configuration.size,
  )
  let database = (database.device, database.inode, database.size)
  let first_settings = if marker is None || retry_empty_catalog {
    Some(self.settings.original)
  } else {
    None
  }
  if self.canonical_journal is Some(_) {
    return @host.select_client_local_combined_store_adoption(
        self.journal_installation,
        state,
        configuration,
        database,
        file.configuration_custody,
        file.journal_custody,
        observation,
        first_settings~,
      )
      .map(value => (value.0, Some(value.1)))
      .map_err(_ => CustodyLost)
  }
  @host.select_client_local_journal_adoption(
    self.journal_installation,
    state,
    configuration,
    database,
    file.configuration_custody,
    file.journal_custody,
    observation,
    first_settings~,
  )
  .map(value => (value, None))
  .map_err(_ => CustodyLost)
}

///|
fn native_journal_adoption_row(
  selection : @host.ClientLocalJournalAdoptionSelection,
) -> @host.ClientJournalPhysicalExactRow {
  match selection {
    @host.InitializeOriginal(first) => first.exact_row()
    @host.ObserveRetainedOriginal(row) => row
  }
}
