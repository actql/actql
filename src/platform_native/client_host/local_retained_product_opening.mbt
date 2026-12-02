///|
priv struct NativeLocalRetainedProductPhysical {
  state : @filesystem.Root
  state_path : String
  database : @filesystem.NativeFileGeneration
  initialization : Bytes
  account : @authorization.AdmittedAccountConfiguration
  account_original : Bytes
  source_generation : @filesystem.NativeFileGeneration
  initialization_physical : @host.ClientLocalInitializationPhysical
  markers : @host.ClientLocalRetainedJournalMarkers
}

///|
/// Holds the existing state FD and Journal connection before settings
/// classification. On admission these are moved into the ordinary capture.
struct NativeLocalRetainedProductOpening {
  parent_path : String
  reference_status : Bool
  reference_source : (String, String)?
  diagnostic_ceiling : Int
  resources : NativeLocalJournalOriginalResources
  acquisition : NativeLocalAdoptionOpenFailure
  crypto : @crypto.Library
  mut attempted : Bool
  mut physical : NativeLocalRetainedProductPhysical?
  mut db : @sqlite.Database?
  mut db_failure : @sqlite.NativeSqliteOpenFailure?
  mut settings : (
    @host.ClientLocalRetainedSettingsManifest,
    @host.ClientLocalRetainedProductSettings?,
  )?
}

///|
pub fn prepare_native_local_retained_product_opening(
  parent_path : String,
  diagnostic_ceiling : Int,
  host : @arena.InstalledArenaHost,
  pair : @arena.InstalledArenaLocalHostResources,
  read : @arena.InstalledArenaOriginalRead,
  crypto : @crypto.Library,
  metadata_retained : Int64,
  reference_status? : Bool = false,
  reference_source? : (String, String)? = None,
) -> NativeLocalRetainedProductOpening {
  {
    parent_path,
    reference_status,
    reference_source,
    diagnostic_ceiling,
    resources: native_local_journal_original_resources(
      host, pair, read, metadata_retained,
    ),
    acquisition: new_local_adoption_open_failure(),
    crypto,
    attempted: false,
    physical: None,
    db: None,
    db_failure: None,
    settings: None,
  }
}

///|
priv suberror RetainedProductOpeningStop {
  RetainedProductOpeningStop(NativeLocalAdoptionIssue)
}

///|
fn[T] retained_product_value(
  result : Result[T, NativeLocalAdoptionIssue],
) -> T raise RetainedProductOpeningStop {
  match result {
    Ok(value) => value
    Err(issue) => raise RetainedProductOpeningStop(issue)
  }
}

///|
fn NativeLocalRetainedProductOpening::observe_physical(
  self : NativeLocalRetainedProductOpening,
) -> Result[NativeLocalRetainedProductPhysical, NativeLocalAdoptionIssue] {
  let custody = Some(self.acquisition)
  let opening = CurrentOriginalReadRoots(self.diagnostic_ceiling)
  let state_name = @host.client_local_journal_state_directory()
  let state_path = self.parent_path + "/" + state_name
  let (source_path, source_name) = match self.reference_source {
    None =>
      (
        self.parent_path + "/source",
        @host.client_local_product_sdk_settings().account,
      )
    Some((path, name)) => {
      guard self.reference_status &&
        path.length() <= 4096 &&
        local_adoption_name(name) else {
        return Err(InvalidInput)
      }
      (path, name)
    }
  }
  let prepare = Some(value => self.resources.prepare_account_construction(value))
  try {
    let parent = retained_product_value(
      local_adoption_open_private_root(
        self.parent_path,
        custody,
        root_opening=opening,
      ),
    )
    self.acquisition.parent = Some(parent)
    let state = retained_product_value(
      local_adoption_open_child(parent, state_name, custody),
    )
    self.acquisition.root = Some(state)
    let ownership = retained_product_value(
      state.private_ownership().map_err(issue => Filesystem(issue)),
    )
    retained_product_value(
      state
      .lock_original_directory(ownership)
      .map_err(issue => Filesystem(issue)),
    )
    let source = retained_product_value(
      local_adoption_open_private_root(
        source_path,
        custody,
        root_opening=opening,
      ),
    )
    self.acquisition.source_root = Some(source)
    let source_ownership = retained_product_value(
      source.private_ownership().map_err(issue => Filesystem(issue)),
    )
    let parent_ownership = retained_product_value(
      parent.private_ownership().map_err(issue => Filesystem(issue)),
    )
    let (account_original, source_generation) = retained_product_value(
      local_account_read(source, source_name, None, prepare, retain=true),
    )
    let account = retained_product_value(
      local_account_decode(account_original, prepare),
    )
    let (initialization, _) = retained_product_value(
      local_adoption_read(state, "initialization.json", 8192L),
    )
    let nonce = retained_product_value(
      @host.client_local_initialization_record_nonce(initialization).map_err(_ => {
        CustodyLost
      }),
    )
    let (configuration, _) = retained_product_value(
      local_adoption_read(state, "configuration-custody.json", 8192L),
    )
    let (staged_account, configuration_generation) = retained_product_value(
      local_account_read(
        state,
        source_name,
        Some(account_original.length().to_int64()),
        prepare,
      ),
    )
    if staged_account != account_original {
      return Err(SourceChanged)
    }
    let (journal, _) = retained_product_value(
      local_adoption_read(state, "journal-custody.json", 8192L),
    )
    let (marker, _) = retained_product_value(
      local_adoption_read(state, "journal-initializing.json", 8192L),
    )
    let database = retained_product_value(
      state
      .inspect_generation(@host.client_local_journal_database_filename())
      .map_err(issue => Filesystem(issue)),
    )
    guard marker == journal &&
      source.verify_generation(source_name, source_generation) &&
      database is Some(database) else {
      return Err(CustodyLost)
    }
    let physical : NativeLocalRetainedProductPhysical = {
      state,
      state_path,
      database,
      initialization,
      account,
      account_original,
      source_generation,
      initialization_physical: {
        nonce,
        parent: (parent_ownership.device, parent_ownership.inode),
        root: (ownership.device, ownership.inode),
        source_root: (source_ownership.device, source_ownership.inode),
        source_file: source_name,
        source_path,
        source_generation: (
          source_generation.device,
          source_generation.inode,
          source_generation.size,
        ),
        state_name,
      },
      markers: {
        state_identity: (ownership.device, ownership.inode),
        configuration_generation: (
          configuration_generation.device,
          configuration_generation.inode,
          configuration_generation.size,
        ),
        database_generation: (database.device, database.inode, database.size),
        configuration,
        journal,
      },
    }
    if database.size <= 0L {
      if @host.client_local_retained_journal_initialization_interrupted(
          account,
          account_original,
          physical.initialization_physical,
          initialization,
          physical.markers,
          marker,
        ) {
        return Err(InterruptedInitialization)
      }
      return Err(CustodyLost)
    }
    Ok(physical)
  } catch {
    RetainedProductOpeningStop(issue) => {
      self.acquisition.original_issue = issue
      Err(issue)
    }
  }
}

///|
fn NativeLocalRetainedProductOpening::observe_original(
  self : NativeLocalRetainedProductOpening,
) -> Result[@host.ClientLocalRetainedProductSettings?, NativeLocalAdoptionIssue] {
  if self.attempted {
    return Err(CustodyLost)
  }
  self.attempted = true
  try {
    let resources = self.resources
    let physical = retained_product_value(
      resources.stage(@arena.HostRead, () => self.observe_physical()),
    )
    self.physical = Some(physical)
    let library = retained_product_value(
      resources.host
      .borrow_local_host_sqlite(resources.pair)
      .map_err(issue => OriginalResources(issue)),
    )
    let filename = @host.client_local_journal_database_filename()
    let database = retained_product_value(
      resources.stage(@arena.HostSqlite, () => {
        let shared_wal_bytes = match
          resources.host.select_local_host_journal_shared_wal(resources.pair) {
          Ok(bytes) => bytes
          Err(issue) => return Err(OriginalResources(issue))
        }
        match
          library.open_owned_shared_journal_with_custody(
            physical.state_path + "/" + filename,
            {
              device: physical.database.device,
              inode: physical.database.inode,
            },
            131072L,
            shared_wal_bytes,
            existing=true,
          ) {
          Ok(database) => {
            self.db = Some(database)
            Ok(database)
          }
          Err(failure) => {
            self.db_failure = Some(failure)
            Err(Physical(failure.issue()))
          }
        }
      }),
    )
    let selected = retained_product_value(
      resources.audit_read_stage(database, self.crypto, queries => {
        queries.with_original_journal_snapshot(queries.access(), () => {
          try {
            retained_product_value(
              queries
              .query(() => database.read_data_version())
              .bind(value => value)
              .map_err(issue => Physical(issue)),
            )
            |> ignore
            let _ = retained_product_value(
              queries
              .query(() => database.read_local_journal_catalog())
              .bind(value => value)
              .map_err(issue => Physical(issue)),
            )
            let target = @host.client_local_journal_settings_manifest_point()
            let manifest = retained_product_value(
              queries
              .funded_row(
                @host.ReadKey(target.key),
                target.max_body_bytes,
                NativeLocalJournalReadQueries::fund_bounded_row,
              )
              .map_err(issue => Physical(issue)),
            )
            let installed = retained_product_value(
              @host.select_client_local_journal_installation(
                physical.account,
                physical.account_original,
                manifest.body,
                physical.initialization_physical,
                physical.initialization,
              ).map_err(_ => CustodyLost),
            )
            let markers = physical.markers
            let selection = retained_product_value(
              @host.select_client_local_journal_adoption(
                installed,
                markers.state_identity,
                markers.configuration_generation,
                markers.database_generation,
                markers.configuration,
                markers.journal,
                @host.RetainedMarker(markers.journal),
              ).map_err(_ => CustodyLost),
            )
            guard selection is @host.ObserveRetainedOriginal(expected) else {
              return Err(CustodyLost)
            }
            let adoption = retained_product_value(
              queries.match_canonical_adoption(expected),
            )
            let original = retained_product_value(
              @host.select_client_local_retained_settings_manifest(
                installed,
                physical.markers,
                Some({
                  key: adoption.key,
                  revision: adoption.revision,
                  body: adoption.body,
                }),
                manifest,
              ).map_err(_ => CustodyLost),
            )
            let role = if self.reference_source is None {
              Some(
                retained_product_value(
                  original.product_settings().map_err(_ => CustodyLost),
                ),
              )
            } else {
              None
            }
            Ok((original, role))
          } catch {
            RetainedProductOpeningStop(issue) => Err(issue)
          }
        })
      }),
    )
    self.settings = Some(selected)
    Ok(selected.1)
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
  }
}

///|
pub fn NativeLocalRetainedProductOpening::observe(
  self : NativeLocalRetainedProductOpening,
) -> Result[@host.ClientLocalRetainedProductSettings, NativeLocalAdoptionIssue] {
  guard self.reference_source is None else { return Err(InvalidInput) }
  self
  .observe_original()
  .bind(role => {
    match role {
      Some(role) => Ok(role)
      None => Err(CustodyLost)
    }
  })
}

///|
pub fn NativeLocalRetainedProductOpening::observe_reference_status(
  self : NativeLocalRetainedProductOpening,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.reference_status && self.reference_source is Some(_) else {
    return Err(InvalidInput)
  }
  self.observe_original().map(_ => ())
}

///|
pub fn NativeLocalRetainedProductOpening::metadata_retained(
  self : NativeLocalRetainedProductOpening,
) -> Int64 {
  self.resources.metadata_retained
}

///|
pub fn NativeLocalRetainedProductOpening::close(
  self : NativeLocalRetainedProductOpening,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.resources
  .finish_pending_leave()
  .bind(_ => {
    if self.db is None && self.db_failure is None {
      return Ok(())
    }
    self.resources.stage(
      @arena.HostSqlite,
      () => {
        if self.db_failure is Some(failure) {
          match failure.retry_cleanup() {
            Ok(_) => self.db_failure = None
            Err(issue) => return Err(Physical(issue))
          }
        }
        if self.db is Some(database) {
          match database.close_checked() {
            Ok(_) => self.db = None
            Err(issue) => return Err(Physical(issue))
          }
        }
        Ok(())
      },
      cleanup=true,
    )
  })
  .bind(_ => {
    if self.acquisition.root is None &&
      self.acquisition.parent is None &&
      self.acquisition.source_root is None &&
      self.acquisition.root_acquisition is None {
      return Ok(())
    }
    self.resources.stage(
      @arena.HostRead,
      () => self.acquisition.retry_cleanup(),
      cleanup=true,
    )
  })
}
