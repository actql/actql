///|
// Retained originals inside the existing Journal capture, not another resource
// Owner. Only an actual successful enter sets active_phase; only its original
// physical leave clears it. An interrupted exchange stays cleanup-only.
priv struct NativeLocalJournalOriginalResources {
  host : @arena.InstalledArenaHost
  pair : @arena.InstalledArenaLocalHostResources
  read : @arena.InstalledArenaOriginalRead
  mut host_metadata_retained : Int64
  metadata_owners : Array[NativeLocalReadMetadata]
  mut metadata_read : NativeLocalReadMetadata?
  mut mock_project : NativeLocalSdkMockProject?
  mut account_construction_issue : NativeLocalAdoptionIssue?
  mut active_phase : @arena.InstalledArenaLocalHostPhase?
  mut interrupted : Bool
  // One existing original flight, retained through a failed switch.
  mut store_operation : NativeLocalStoreOperationReceiver?
  // The combined Store's original candidate. The Database owns the actual
  // association and confirms it before this operation can be lent.
  mut combined_store_operation : NativeLocalStoreOperation?
  waiting_model_controls : Map[
    NativeLocalSourceControlKey,
    NativeLocalSourceControl,
  ]
  mut observation : NativeInstalledJournalObservation?
}

///|
fn native_local_journal_original_resources(
  host : @arena.InstalledArenaHost,
  pair : @arena.InstalledArenaLocalHostResources,
  read : @arena.InstalledArenaOriginalRead,
  metadata_retained : Int64,
) -> NativeLocalJournalOriginalResources {
  {
    host,
    pair,
    read,
    // The existing caller's held Account/settings prefix uses this Read.
    host_metadata_retained: metadata_retained,
    metadata_owners: [],
    metadata_read: None,
    mock_project: None,
    account_construction_issue: None,
    active_phase: None,
    interrupted: false,
    store_operation: None,
    combined_store_operation: None,
    waiting_model_controls: {},
    observation: None,
  }
}

///|
/// Prepare the existing Journal capture using an already claimed same-Host
/// pair. Retain the capture before open. This constructor performs no I/O,
/// claim, Library selection, current admission or numerical capacity issue.
/// The original Session must have been acquired inside this original Read.
pub fn prepare_native_local_journal_capture_with_original_resources(
  session : NativeLocalAdoptionSession,
  host : @arena.InstalledArenaHost,
  pair : @arena.InstalledArenaLocalHostResources,
  read : @arena.InstalledArenaOriginalRead,
  crypto : @crypto.Library,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  metadata_retained~ : Int64 = 0L,
) -> NativeLocalJournalCapture {
  {
    session,
    library: None,
    original_resources: Some(
      native_local_journal_original_resources(
        host, pair, read, metadata_retained,
      ),
    ),
    command_preparation_journal: false,
    signing_installations: [],
    initial_signing: None,
    delivery_turn: @async.Mutex(),
    read_returned: @async.Cond(),
    file_site_placement: None,
    read_operation: @host.client_journal_read_operation_idle(),
    async_read: None,
    read_material: None,
    read_transfer: None,
    installed_source_check_wire: None,
    configured_account_observation: None,
    read_accounts: None,
    configured_decisions: None,
    read_configured_account: None,
    read_bindings: [],
    read_committed_results: [],
    read_preimages: [],
    read_evidence: [],
    read_operation_issue: None,
    status_writer_cleanup: None,
    owner_cursor_signing: None,
    opening_database: None,
    opening_physical_failure: None,
    opening_inspection: None,
    crypto,
    ttl_ms,
    max_records,
    max_snapshot_bytes,
    max_retained_intent_bytes,
    opening: JournalNotAttempted,
    closing: false,
    cleanup_acknowledged: false,
  }
}

///|
/// Carry the actual explicit first-initialization key and policy into the same
/// Journal capture. Only its original durable marker can select initialization;
/// retained/ambiguous originals refuse these inputs rather than regenerating.
pub fn prepare_native_local_initial_journal_capture_with_original_resources(
  session : NativeLocalAdoptionSession,
  host : @arena.InstalledArenaHost,
  pair : @arena.InstalledArenaLocalHostResources,
  read : @arena.InstalledArenaOriginalRead,
  crypto : @crypto.Library,
  material : NativeLocalInitialSigningMaterial,
  policy : @host.ClientLocalSigningBootstrapPolicy,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  metadata_retained~ : Int64 = 0L,
) -> NativeLocalJournalCapture {
  let capture = prepare_native_local_journal_capture_with_original_resources(
    session,
    host,
    pair,
    read,
    crypto,
    ttl_ms,
    max_records,
    max_snapshot_bytes,
    max_retained_intent_bytes~,
    metadata_retained~,
  )
  { ..capture, initial_signing: Some((material, policy)), }
}

///|
fn[T] NativeLocalJournalOriginalResources::stage(
  self : NativeLocalJournalOriginalResources,
  phase : @arena.InstalledArenaLocalHostPhase,
  operation : () -> Result[T, NativeLocalAdoptionIssue],
  cleanup~ : Bool = false,
) -> Result[T, NativeLocalAdoptionIssue] {
  self
  .enter_stage(phase, cleanup)
  .bind(_ => self.finish_stage(operation(), cleanup))
}

///|
fn NativeLocalJournalOriginalResources::enter_stage(
  self : Self,
  phase : @arena.InstalledArenaLocalHostPhase,
  cleanup : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.active_phase is Some(_) || self.interrupted {
    return Err(OriginalResourceScopePending)
  }
  if !cleanup {
    if self.account_construction_issue is Some(issue) {
      return Err(issue)
    }
    match
      self.host.require_local_host_consuming_read_current(self.pair, self.read) {
      Err(issue) => return Err(OriginalResources(issue))
      Ok(_) => ()
    }
  }
  let entered = if cleanup {
    self.host.enter_local_host_cleanup(self.pair, phase)
  } else {
    self.host.enter_local_host_phase(self.pair, phase)
  }
  match entered {
    Err(issue) => {
      self.interrupted = true
      return Err(OriginalResources(issue))
    }
    Ok(_) => self.active_phase = Some(phase)
  }
  Ok(())
}

///|
fn[T] NativeLocalJournalOriginalResources::finish_stage(
  self : Self,
  observed : Result[T, NativeLocalAdoptionIssue],
  cleanup : Bool,
) -> Result[T, NativeLocalAdoptionIssue] {
  let result = match self.account_construction_issue {
    Some(issue) if !cleanup => Err(issue)
    _ => observed
  }
  if self.interrupted {
    return match result {
      Err(issue) => Err(issue)
      Ok(_) => Err(OriginalResourceScopePending)
    }
  }
  match self.host.leave_local_host_phase(self.pair) {
    Ok(_) => {
      self.active_phase = None
      result
    }
    Err(issue) => {
      self.interrupted = true
      let primary = match result {
        Err(original) => Some(original)
        Ok(_) => None
      }
      Err(OriginalResourceLeave(primary, issue))
    }
  }
}

///|
// Cleanup retries only this original pending leave, never the protected stage.
fn NativeLocalJournalOriginalResources::finish_pending_leave(
  self : NativeLocalJournalOriginalResources,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.store_operation is Some(_) {
    return Err(OriginalResourceScopePending)
  }
  self.finish_owned_pending_leave()
}

///|
// The same flight alone may recover its pending original phase. A refused
// second receiver cannot retire the first receiver's Read, SQL or business.
fn NativeLocalJournalOriginalResources::finish_pending_store_leave(
  self : NativeLocalJournalOriginalResources,
  receiver : NativeLocalStoreOperationReceiver,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.store_operation is Some(original) &&
    physical_equal(original, receiver) else {
    return Err(OriginalResourceScopePending)
  }
  self.finish_owned_pending_leave()
}

///|
fn NativeLocalJournalOriginalResources::finish_owned_pending_leave(
  self : NativeLocalJournalOriginalResources,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.active_phase is Some(_) {
    match self.host.leave_local_host_phase(self.pair) {
      Err(issue) => return Err(OriginalResources(issue))
      Ok(_) => self.active_phase = None
    }
  }
  self.interrupted = false
  Ok(())
}

///|
fn NativeLocalJournalCapture::open_original_journal(
  self : NativeLocalJournalCapture,
  original : NativeLocalJournalOriginalResources,
) -> Result[NativeLocalHostConnection, NativeLocalJournalOpenFailure] {
  if self.session.journal_open_failure is Some(failure) {
    return Err(failure)
  }
  match self.open_original_journal_stages(original) {
    Ok(host) => Ok(host)
    Err(issue) => {
      // Publish the actual DB into the original failure before clearing the
      // opening slot. A failed leave cannot discard a successfully opened DB.
      let issue = match self.opening_inspection {
        Some(inspection) => InspectionPending(None, issue, inspection)
        None => issue
      }
      let retained = match self.opening_database {
        Some(database) => DatabasePending(database, issue)
        None => issue
      }
      let failure = self.session.retain_journal_open_failure_with_resources(
        retained,
        Some(original),
        physical_open_failure=self.opening_physical_failure,
      )
      self.opening_database = None
      self.opening_physical_failure = None
      self.opening_inspection = None
      Err(failure)
    }
  }
}

///|
fn NativeLocalJournalOriginalResources::fund_initial_journal_writes(
  self : Self,
  session : NativeLocalAdoptionSession,
) -> Bool {
  let files = session.settings.files
  let count = files.length().to_int64() + 2L
  let key_units = files
    .iter()
    .fold(init=0L, (total, file) => total + 5L + file.name.length().to_int64())
  // The first Write owns its mutation records and keys. Its bodies borrow
  // the admitted configuration bytes.
  let plan : @authorization.AccountConfigurationConstructionUnits = {
    ..local_account_construction_zero,
    record_headers: 3L + 2L * count,
    reference_slots: 5L + 5L * count,
    owned_utf16_units: key_units,
  }
  self.prepare_account_construction({ retained: plan, execution: plan, })
}

///|
fn NativeLocalJournalCapture::open_original_journal_stages(
  self : NativeLocalJournalCapture,
  original : NativeLocalJournalOriginalResources,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  if !valid_local_journal_options(
      self.ttl_ms,
      self.max_records,
      self.max_snapshot_bytes,
      max_retained_intent_bytes=self.max_retained_intent_bytes,
      epoch_profile=self.session.submission_epoch_profile(),
    ) {
    return Err(InvalidInput)
  }
  let canonical = self.session.canonical_journal is Some(_)
  let (file, marker, selection, custody_cid, reopen) = match
    original.stage(@arena.HostRead, fn() {
      match self.session.require_current_original_read_roots() {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let file = match
        self.session.prepare_journal_file_original(
          construction=Some(value => {
            original.prepare_account_construction(value)
          }),
        ) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      let marker = match
        self.session.observe_journal_marker(
          file.ownership,
          file.journal_custody,
        ) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      let reopen = if canonical &&
        marker is Some(_) &&
        !self.session.existing_only &&
        self.session.retained_product is None &&
        self.initial_signing is None {
        self.session.journal_adoption_open
      } else {
        None
      }
      if marker is None && !original.fund_initial_journal_writes(self.session) {
        return Err(ConfigurationLimit)
      }
      let (selection, custody_cid) = match
        self.session.select_journal_adoption_with_custody(file, marker) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      Ok((file, marker, selection, custody_cid, reopen))
    }) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // Only the actual original marker selects first initialization. Existing
  // Session admission and the existing-only open retain missing-state refusals.
  let ownership = file.ownership
  let adoption_body = file.journal_custody
  let first = selection is @host.InitializeOriginal(_)
  if !first && self.initial_signing is Some(_) {
    return Err(AmbiguousInitialization)
  }
  let database_path = self.session.state_path +
    "/" +
    self.session.journal_filename()
  let configured_https_policy = match self.session.initialization {
    ConfiguredHttpsGenesis(principal, connection, scope) => {
      guard first else { return Err(CustodyLost) }
      match
        original.stage(@arena.HostRead, () => {
          self.session.select_initial_configured_https_policy(
            principal, connection, scope, adoption_body,
          )
        }) {
        Ok(policy) => Some(policy)
        Err(issue) => return Err(issue)
      }
    }
    SharedGenesis | WithOperationCustody =>
      self.session.retained_product.bind(opening => {
        opening.configured_https_policy
      })
  }
  let (database, retry_empty_catalog) = if self.session.retained_product
    is Some(retained) {
    guard !first &&
      canonical &&
      physical_equal(retained.resources.host, original.host) &&
      physical_equal(retained.resources.pair, original.pair) &&
      physical_equal(retained.resources.read, original.read) &&
      retained.physical is Some(physical) &&
      ownership.device == physical.database.device &&
      ownership.inode == physical.database.inode &&
      retained.db is Some(database) else {
      return Err(CustodyLost)
    }
    self.opening_database = Some(database)
    retained.db = None
    (database, false)
  } else {
    match
      original.stage(@arena.HostSqlite, fn() {
        let opening : Result[(@sqlite.Database, Bool), NativeLocalAdoptionIssue] = if reopen
          is Some(open) {
          open(database_path, @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()).map_err(issue => {
              Physical(issue)
            },
          )
        } else if canonical {
          guard self.session.journal_open is Some(open) else {
            return Err(UninstalledBootstrapProfile)
          }
          open(
            database_path,
            first,
            @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
          )
          .map(value => (value, false))
          .map_err(issue => Physical(issue))
        } else {
          match original.host.borrow_local_host_sqlite(original.pair) {
            Ok(library) =>
              self
              .open_legacy_journal_database(
                library, database_path, ownership, first,
              )
              .map(value => (value, false))
            Err(issue) => Err(OriginalResources(issue))
          }
        }
        match opening {
          Err(issue) => Err(issue)
          Ok((database, retry)) => {
            self.opening_database = Some(database)
            Ok((database, retry))
          }
        }
      }) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
  }
  let (selection, custody_cid) = if retry_empty_catalog {
    match
      original.stage(@arena.HostRead, () => {
        self.session
        .require_current_original_read_roots()
        .bind(_ => {
          guard marker is Some(expected) &&
            local_adoption_read(
              self.session.root,
              "journal-initializing.json",
              8192L,
            )
            is Ok((current, _)) &&
            current == expected &&
            self.session.root.inspect_generation(
              self.session.journal_filename(),
            )
            is Ok(Some(generation)) &&
            generation.device == ownership.device &&
            generation.inode == ownership.inode else {
            return Err(CustodyLost)
          }
          if !original.fund_initial_journal_writes(self.session) {
            return Err(ConfigurationLimit)
          }
          self.session.select_journal_adoption_with_custody(
            file,
            marker,
            retry_empty_catalog=true,
          )
        })
      }) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    (selection, custody_cid)
  }
  let (epoch, journal) = match
    original.bootstrap_read_stage(database, self.crypto, fn(
      queries,
      bootstrap,
    ) {
      let initial = match self.initial_signing {
        None => None
        Some((material, policy)) =>
          match
            self.session.prepare_initial_signing_capture(
              material,
              policy,
              self.crypto,
              adoption_body,
            ) {
            Err(issue) => return Err(issue)
            Ok(value) => Some(value)
          }
      }
      self.session.bind_journal_sqlite_originals(
        database,
        self.crypto,
        selection,
        initial,
        self.ttl_ms,
        self.max_records,
        reads=Some(bootstrap.reads),
        bootstrap=Some(bootstrap),
        opening_ownership=Some(ownership),
        canonical_queries=if canonical { Some(queries) } else { None },
        adoption_marker=custody_cid.map(_ => adoption_body),
        max_retained_intent_bytes=self.max_retained_intent_bytes,
      )
    }) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let adoption_cid = match custody_cid {
    Some(value) => value
    None =>
      match
        original.stage(@arena.HostRead, fn() {
          local_adoption_digest(self.crypto, adoption_body)
        }) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
  }
  let connected : NativeLocalHostConnection = {
    session: self.session,
    database,
    epoch,
    journal,
    publication_clocks: @host.ClientPublicationClockConfirmation::new(),
    adoption_body,
    adoption_cid,
    combined_adoption: custody_cid.map(value => (selection, value)),
    ownership,
    journal_stamp: None,
    closed: false,
    database_closed: false,
    session_closed: false,
    configured_https_policy,
    packaged_runtime: None,
    compared_model_environment: None,
    worker_provisioning_attempt: None,
    reviewer_signing_attempt: None,
    host_attestation_signing_attempt: None,
    returned_discovery_credentials: [],
    discovery_retirement_unconfirmed: None,
  }
  match original.check_opened_journal_originals(connected) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    connected.bootstrap_signing_originals_in_original_open(
      original,
      self.crypto,
      self.signing_installations,
      first,
    ) {
    Err(issue) => Err(issue)
    Ok(_) => Ok(connected)
  }
}

///|
// The open's source admission precedes the first database acquisition. Trusted
// Read/SQL exchanges do not create new source/configuration observations. Keep
// the actual database target, physical fence and selected retained rows here.
fn NativeLocalJournalOriginalResources::check_opened_journal_originals(
  self : NativeLocalJournalOriginalResources,
  host : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match
    self.stage(@arena.HostSqlite, fn() {
      host.check_binding_fence_in_original_sqlite()
    }) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    self.stage(@arena.HostRead, fn() {
      match host.session.require_current_original_read_roots() {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      host.check_database_file_original()
    }) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.audit_read_stage(host.database, host.epoch.crypto, queries => {
    let selected = host.session.settings
    queries.check_retained_configuration(selected, Some(selected.manifest))
  })
}

///|
priv enum NativeLocalJournalCurrentRows {
  ManifestCurrent(@host.ClientJournalPointFact?)
  InstallationRowsCurrent(@host.ClientJournalOriginalDataStamp?)
}

///|
fn NativeLocalJournalOriginalResources::check_journal_current(
  self : NativeLocalJournalOriginalResources,
  host : NativeLocalHostConnection,
  retained_runtime~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  // Currentness can be observed independently of any public Read, for
  // example by a returned Store flight. Give that audit its own extent.
  let verification = if self.metadata_read is None {
    let metadata = self.lend_metadata()
    self.metadata_read = Some(metadata)
    Some(metadata)
  } else {
    None
  }
  defer (if verification is Some(metadata) {
    self.finish_metadata_read(metadata, Operation, retain_installation=false)
  })
  let mut admitted = false
  defer (if !admitted && host.journal_stamp is Some(owner) {
    owner.generation.invalidate()
    owner.manifest = None
  })
  let checked = @host.check_client_journal_current(
    host,
    self,
    // The Runtime callback owns its original Read bracket.
    (host, _) => host.check_binding_read_prefix(retained_runtime~),
    (host, original) => {
      original.stage(@arena.HostSqlite, fn() {
        host.check_binding_fence_in_original_sqlite()
      })
    },
    (host, original) => {
      original.stage(@arena.HostRead, fn() {
        match host.session.require_current_original_read_roots() {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        host.observe_binding_read_original(
          construction=Some(value => {
            original.prepare_account_construction(value)
          }),
        )
      })
    },
    (host, original, file) => {
      original.audit_read_stage(
        host.database,
        host.epoch.crypto,
        queries => {
          let reads = queries.access()
          if host.session.canonical_journal is Some(installation) {
            return queries
              .check_stamped_installation_rows(reads, host, installation)
              .map(value => InstallationRowsCurrent(value))
          }
          queries.with_stamped_journal_rows(reads, stamp => {
            let updated = match
              queries.check_configuration_manifest(host, stamp) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            queries
            .check_retained_configuration(host.session.settings, None)
            .bind(_ => {
              local_adoption_row(
                host.database,
                host.adoption_row_body(),
                reads=Some(reads),
              )
            })
            .map(_ => ManifestCurrent(updated))
          })
        },
        stamp_original=Some((host, file)),
      )
    },
  )
  match checked {
    Err(issue) => Err(issue)
    Ok(rows) => {
      match rows {
        ManifestCurrent(fact) =>
          if host.journal_stamp is Some(owner) {
            owner.manifest = fact
          }
        InstallationRowsCurrent(Some(stamp)) => {
          guard host.session.canonical_journal is Some(installation) &&
            stamp.retain_installation_rows_after_return(installation) else {
            return Err(CustodyLost)
          }
        }
        InstallationRowsCurrent(None) => ()
      }
      admitted = true
      Ok(())
    }
  }
}

///|
fn NativeLocalJournalOriginalResources::cleanup_journal_failure(
  self : NativeLocalJournalOriginalResources,
  failure : NativeLocalJournalOpenFailure,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.finish_pending_leave() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    self.stage(
      @arena.HostRead,
      fn() { failure.cleanup_read_prefix() },
      cleanup=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    self.stage(
      @arena.HostSqlite,
      fn() {
        match failure.close_inspection_database() {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        failure.close_original_database()
      },
      cleanup=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    self.stage(
      @arena.HostRead,
      fn() { failure.close_inspection_snapshot() },
      cleanup=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.stage(
    @arena.HostRead,
    fn() { failure.acquisition.retry_cleanup() },
    cleanup=true,
  )
}

///|
fn NativeLocalJournalOriginalResources::close_journal(
  self : NativeLocalJournalOriginalResources,
  host : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  host.closed = true
  match self.finish_pending_leave() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if host.reviewer_signing_attempt is Some(_) ||
    host.host_attestation_signing_attempt is Some(_) {
    match
      self.stage(
        @arena.HostRead,
        fn() { host.close_original_signing_attempts() },
        cleanup=true,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  match
    self.stage(
      @arena.HostSqlite,
      fn() {
        self.observation = None
        host.close_journal_database()
      },
      cleanup=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.stage(
    @arena.HostRead,
    fn() {
      match host.close_journal_session() {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      close_local_session_owned_root_descriptors(host.session)
    },
    cleanup=true,
  )
}

///|
fn NativeLocalJournalOriginalResources::close_unopened_session(
  self : NativeLocalJournalOriginalResources,
  session : NativeLocalAdoptionSession,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.finish_pending_leave() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.stage(
    @arena.HostRead,
    fn() {
      if session.close() {
        close_local_session_owned_root_descriptors(session)
      } else {
        Err(CustodyLost)
      }
    },
    cleanup=true,
  )
}

///|
fn NativeLocalJournalCapture::open_legacy_journal_database(
  self : NativeLocalJournalCapture,
  library : @sqlite.Library,
  database_path : String,
  ownership : @filesystem.NativeFileOwnership,
  first : Bool,
) -> Result[@sqlite.Database, NativeLocalAdoptionIssue] {
  if self.command_preparation_journal {
    let selected = if first {
      library.initialize_owned_journal_database_with_custody(
        database_path, ownership, 131072L,
      )
    } else {
      library.open_existing_journal_database_with_custody(
        database_path, 131072L,
      )
    }
    match selected {
      Ok(database) => Ok(database)
      Err(failure) => {
        self.opening_physical_failure = Some(failure)
        Err(Physical(failure.issue()))
      }
    }
  } else {
    (if first {
      library.initialize_owned_database(database_path, ownership, 131072L)
    } else {
      library.open_existing_database(database_path, 131072L)
    }).map_err(issue => Physical(issue))
  }
}
