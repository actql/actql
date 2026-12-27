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
  // Borrow the Runtime, never a contract that could survive its close.
  runtime : NativeLocalPackagedRuntime?
  mut parent_path : String
  diagnostic_ceiling : Int32
  resources : NativeLocalJournalOriginalResources
  journal_open : NativeLocalJournalOpen
  durability : @host.ClientJournalDurability
  root_primitives : @filesystem.LocalRootPrimitives?
  acquisition : NativeLocalAdoptionOpenFailure
  crypto : @crypto.Library
  shared : Bool
  mut attempted : Bool
  mut physical : NativeLocalRetainedProductPhysical?
  mut db : @sqlite.Database?
  mut db_failure : @sqlite.NativeSqliteOpenFailure?
  mut settings : (Bytes, @host.ClientLocalRetainedProductSettings, String)?
  mut initial_product : NativeLocalProductConfigurationCapture?
  mut operator_host : NativeLocalOperatorHostCapture?
  mut operator_limits : @resources.LedgerLimits?
  mut operator_settings : (LocalHostSettings, String, String)?
  mut effect_review_readers : Array[String]
  mut operator_source : NativeLocalInstalledSources?
  mut unavailable_source : (
    NativeLocalSelectedFile,
    NativeLocalSourceInstallation,
  )?
  mut mock_project : NativeLocalSdkMockProject?
  mut project_read_failure : @bounded_files.NativeBoundedTextFailure?
  mut sdk_adoption_started : Bool
  mut configured_https_policy : @host.ClientLocalNodeValuesInstalledPolicy?
  mut configured_https_operator : (String, String, String)?
  mut publication_store : NativeLocalConfigurationSelection?
}

///|
pub fn prepare_native_local_retained_product_opening(
  parent_path : String,
  diagnostic_ceiling : Int32,
  host : @arena.InstalledArenaHost,
  pair : @arena.InstalledArenaLocalHostResources,
  read : @arena.InstalledArenaOriginalRead,
  crypto : @crypto.Library,
  metadata_retained : Int64,
  journal_open~ : NativeLocalJournalOpen,
  durability~ : @host.ClientJournalDurability = Durable,
  root_primitives? : @filesystem.LocalRootPrimitives,
  shared~ : Bool = false,
  runtime~ : NativeLocalPackagedRuntime? = None,
) -> NativeLocalRetainedProductOpening {
  {
    runtime: match runtime {
      Some(owner) if owner.original_read is Some((h, r)) &&
        physical_equal(h, host) &&
        physical_equal(r, read) => Some(owner)
      _ => None
    },
    parent_path,
    diagnostic_ceiling,
    resources: native_local_journal_original_resources(
      host, pair, read, metadata_retained,
    ),
    journal_open,
    durability,
    root_primitives,
    acquisition: new_local_adoption_open_failure(),
    crypto,
    shared,
    attempted: false,
    physical: None,
    db: None,
    db_failure: None,
    settings: None,
    initial_product: None,
    operator_host: None,
    operator_settings: None,
    operator_limits: None,
    effect_review_readers: [],
    operator_source: None,
    unavailable_source: None,
    mock_project: None,
    project_read_failure: None,
    sdk_adoption_started: false,
    configured_https_policy: None,
    configured_https_operator: None,
    publication_store: None,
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
  configured_https : Bool,
) -> Result[NativeLocalRetainedProductPhysical, NativeLocalAdoptionIssue] {
  let custody = Some(self.acquisition)
  let opening = CurrentOriginalReadRoots(
    self.diagnostic_ceiling,
    self.root_primitives,
  )
  let state_name = @host.client_local_journal_state_directory()
  let state_path = self.parent_path + "/" + state_name
  let source_path = self.parent_path + "/source"
  let source_name = @host.client_local_product_sdk_settings().account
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
      local_adoption_open_child(parent, state_name, custody).map_err(issue => {
        // A retired Request Journal must remain untouched and cannot seed
        // a fresh installation.
        if issue is Filesystem(GenerationMismatch) &&
          parent.inspect_directory("requests") is Ok(Some(_)) {
          LegacyHostRootFormat
        } else {
          issue
        }
      }),
    )
    self.acquisition.root = Some(state)
    let ownership = retained_product_value(
      state.private_ownership().map_err(issue => Filesystem(issue)),
    )
    retained_product_value(
      state
      .lock_original_directory(ownership, shared=self.shared)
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
    if configured_https {
      retained_product_value(
        check_configured_https_journal_extent(state, database),
      )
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
    // The volatile registration owns the catalog. Its empty file only
    // identifies the original custody marker. Existing must still reopen
    // that initialized registration and verify the exact adoption row.
    if self.durability is Volatile {
      guard !configured_https && database.size == 0L else {
        return Err(CustodyLost)
      }
    } else if database.size <= 0L {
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
/// Observe the WAL under the same state Root as the selected database.
fn check_configured_https_journal_extent(
  state : @filesystem.Root,
  database : @filesystem.NativeFileGeneration,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  state
  .inspect_generation(@host.client_local_journal_database_filename() + "-wal")
  .map_err(issue => Filesystem(issue))
  .bind(wal => {
    if @host.configured_https_journal_extent_admitted(
        database.size,
        wal.map(file => file.size).unwrap_or(0L),
      ) {
      Ok(())
    } else {
      Err(Physical(CapacityExceeded))
    }
  })
}

///|
pub fn NativeLocalRetainedProductOpening::observe(
  self : NativeLocalRetainedProductOpening,
  source_access~ : NativeLocalSourceAccess? = None,
) -> Result[@host.ClientLocalRetainedProductSettings, NativeLocalAdoptionIssue] {
  self.observe_product((queries, _, _, manifest, role) => {
    if source_access is Some(access) && role is @host.OperatorProduct(name) {
      return self
        .restore_unavailable_source(queries, manifest, name, access)
        .map(_ => role)
    }
    Ok(role)
  })
}

///|
// Select the measured body of the admitted installation's generation-zero row.
fn retained_product_settings_file(
  queries : NativeLocalJournalReadQueries,
  expected : @host.ClientLocalOriginalConfigurationFile,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let target = @host.client_local_journal_settings_file_point(expected)
  queries
  .funded_row(
    @host.ReadKey(target.key),
    target.max_body_bytes,
    NativeLocalJournalReadQueries::fund_bounded_row,
  )
  .map_err(issue => NativeLocalAdoptionIssue::Physical(issue))
  .bind(row => {
    if row.revision == 0L &&
      row.body.length().to_int64() == expected.size &&
      "sha256:" + @sha.hex(row.body) == expected.content_cid {
      Ok(row.body)
    } else {
      Err(CustodyLost)
    }
  })
}

///|
/// Select the configured policy from the same original installation snapshot
/// that opens the retained Journal. The current Account is a separate input.
pub fn NativeLocalRetainedProductOpening::observe_configured_https_policy(
  self : Self,
  observed_principal : String,
  connection : String,
  scope : String,
  current_account_wire : Bytes,
) -> Result[
  @host.ClientLocalNodeValuesInstalledPolicy?,
  NativeLocalAdoptionIssue,
] {
  self.observe_product(
    (queries, physical, installation, manifest, role) => {
      // The Operator selects its own Run and Source originals during adoption.
      // It still uses the configured transport's fixed Journal opener.
      if role is @host.OperatorProduct(_) {
        return Ok(None)
      }
      guard role is (@host.SdkProduct(_) | @host.SdkEffectProduct(_)) else {
        return Err(UninstalledBootstrapProfile)
      }
      try {
        let current_account = retained_product_value(
          local_account_decode(
            current_account_wire,
            Some(units => self.resources.prepare_account_construction(units)),
          ),
        )
        guard current_account.account_id() == physical.account.account_id() else {
          return Err(ForeignAccount)
        }
        let files = manifest.descriptions()
        fn original(name : String) -> Bytes raise RetainedProductOpeningStop {
          guard files.iter().find_first(file => file.name == name)
            is Some(expected) else {
            raise RetainedProductOpeningStop(CustodyLost)
          }
          retained_product_value(
            retained_product_settings_file(queries, expected),
          )
        }
        let settings = @host.client_local_product_sdk_settings()
        @host.select_client_local_node_values_installed_policy(
          installation,
          {
            account: physical.account_original,
            retention_dependencies: original(settings.retention),
            retention_policy: original(settings.retention_policy),
            store: original(settings.store),
            result_policy: original(settings.result_policy),
          },
          original(settings.profile),
          original(settings.sdk_read),
          observed_principal,
          Some(connection),
          physical.markers.journal,
          bootstrap=@host.ConfiguredHttpsHost,
          restore_https_installation=true,
          https_scope=Some(scope),
          current_account=Some(current_account),
        )
        .map(selected => Some(selected.0))
        .map_err(_ => CustodyLost)
      } catch {
        RetainedProductOpeningStop(issue) => Err(issue)
      }
    },
    configured_https=true,
  )
}

///|
fn NativeLocalJournalReadQueries::fund_settings_manifest_decode(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Bool {
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(parser) else {
    return false
  }
  let files = nodes.to_int64() / 6L
  // Descriptions, their ordered vector and the role's name vector coexist
  // with the admitted cursor. Decimal field parsing borrows that same cursor.
  let descriptions : @authorization.AccountConfigurationConstructionUnits = {
    record_headers: 8L + files,
    reference_slots: 16L + 10L * files,
    scalar_words: 8L + 3L * files,
    owned_utf16_units: bytes.to_int64(),
    owned_wire_bytes: 0L,
  }
  guard local_account_construction_cost(descriptions) is Some(retained) &&
    local_account_construction_cost({
      ..descriptions,
      record_headers: descriptions.record_headers + parser.record_headers,
      reference_slots: descriptions.reference_slots + parser.reference_slots,
      scalar_words: descriptions.scalar_words + parser.scalar_words,
      owned_utf16_units: descriptions.owned_utf16_units +
      parser.owned_utf16_units,
    })
    is Some(execution) else {
    return false
  }
  self.fund_read_metadata(retained, execution) is Ok(_)
}

///|
fn[T] NativeLocalRetainedProductOpening::observe_product(
  self : Self,
  select : (
    NativeLocalJournalReadQueries,
    NativeLocalRetainedProductPhysical,
    @host.ClientLocalJournalInstallationOriginal,
    @host.ClientLocalSettingsManifest,
    @host.ClientLocalRetainedProductSettings,
  ) -> Result[T, NativeLocalAdoptionIssue],
  configured_https~ : Bool = false,
  prepare_publication~ : (() -> Result[Unit, NativeLocalAdoptionIssue])? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  if self.attempted {
    return Err(CustodyLost)
  }
  self.attempted = true
  try {
    let resources = self.resources
    let physical = retained_product_value(
      resources.stage(@arena.HostRead, () => {
        self
        .observe_physical(configured_https)
        .bind(physical => {
          match prepare_publication {
            Some(prepare) => prepare().map(_ => physical)
            None => Ok(physical)
          }
        })
      }),
    )
    self.physical = Some(physical)
    let filename = @host.client_local_journal_database_filename()
    let database = retained_product_value(
      resources.stage(@arena.HostSqlite, () => {
        (self.journal_open)(
          physical.state_path + "/" + filename,
          false,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        .map(database => {
          self.db = Some(database)
          database
        })
        .map_err(issue => Physical(issue))
      }),
    )
    guard (self.durability, database.journal_durability())
      is ((Durable, Durable) | (Volatile, Volatile)) else {
      return Err(CustodyLost)
    }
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
            let target = @host.client_local_journal_settings_manifest_point(
              funded=true,
            )
            let manifest = retained_product_value(
              queries
              .funded_row(
                @host.ReadKey(target.key),
                target.max_body_bytes,
                NativeLocalJournalReadQueries::fund_bounded_row,
              )
              .map_err(issue => Physical(issue)),
            )
            guard manifest.revision == 0L else { return Err(CustodyLost) }
            let settings_manifest = retained_product_value(
              @host.admit_client_local_settings_manifest(
                manifest.body,
                fund=Some((bytes, nodes, depth) => {
                  queries.fund_settings_manifest_decode(bytes, nodes, depth)
                }),
              ).map_err(issue => {
                match issue {
                  @host.ConfigurationLimit => ConfigurationLimit
                  _ => CustodyLost
                }
              }),
            )
            let installed = retained_product_value(
              @host.select_client_local_journal_installation(
                physical.account,
                physical.account_original,
                manifest.body,
                physical.initialization_physical,
                physical.initialization,
                settings_manifest=Some(settings_manifest),
              ).map_err(_ => CustodyLost),
            )
            let markers = physical.markers
            let (selection, custody_cid) = retained_product_value(
              @host.select_client_local_combined_store_adoption(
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
            let role = retained_product_value(
              @host.select_client_local_retained_product_settings_from_adoption(
                installed,
                selection,
                Some({
                  key: adoption.key,
                  revision: adoption.revision,
                  body: adoption.body,
                }),
                manifest,
                settings_manifest=Some(settings_manifest),
              ).map_err(_ => CustodyLost),
            )
            if prepare_publication is Some(_) ||
              (
                !configured_https &&
                role is @host.SdkProduct(_) &&
                physical.account.bootstrap_profile() ==
                Some(@authorization.local_standard_profile_identity())
              ) {
              // A retained Standard installation may open its original
              // checkpoint key only after the issuer completed key startup.
              let target = @host.ReadKey({
                namespace_name: @host.CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE,
                key: @host.CLIENT_CONTENT_EVIDENCE_STARTUP_KEY,
              })
              match
                queries.funded_row(
                  target,
                  @host.CLIENT_CONTENT_EVIDENCE_STARTUP_BYTES.to_int64(),
                  NativeLocalJournalReadQueries::fund_bounded_row,
                ) {
                Err(NotFound) => ()
                _ => return Err(ContentEvidenceKeyUnavailable)
              }
            }
            select(queries, physical, installed, settings_manifest, role).map(value => {
              ((manifest.body, role, custody_cid), value)
            })
          } catch {
            RetainedProductOpeningStop(issue) => Err(issue)
          }
        })
      }),
    )
    self.settings = Some(selected.0)
    Ok(selected.1)
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
  }
}

///|
fn NativeLocalRetainedProductOpening::select_connector_publication_store(
  self : Self,
  principal : String,
) -> Result[
  (NativeLocalConfigurationSelection, String),
  NativeLocalAdoptionIssue,
] {
  let owner = self.acquisition
  guard owner.source_root is Some(source) else { return Err(CustodyLost) }
  let roles = @host.client_local_product_sdk_settings()
  let results = @host.client_local_publication_results_directory()
  select_native_local_configuration(
    source,
    roles.account,
    // Explicit retained publication selects the existing connector roster.
    roles.file_names(include_file_read=false),
    Some(self.parent_path + "/" + results),
    self.crypto,
    custody=Some(owner),
    root_opening=CurrentOriginalReadRoots(
      self.diagnostic_ceiling,
      self.root_primitives,
    ),
    construction=Some(value => {
      self.resources.prepare_account_construction(value)
    }),
  ).bind(settings => {
    guard settings.files.iter().find_first(file => file.name == roles.store)
      is Some(store) else {
      return Err(CustodyLost)
    }
    @host.client_local_product_store_authority_for_original(
      self.parent_path + "/source",
      principal,
      store.body,
    )
    .map(authority => (settings, authority))
    .map_err(_ => PublicationBootstrap(@publication_store.InvalidConfiguration))
  })
}

///|
/// An explicit Effect publication holds the retained Journal and Store without
/// starting an SDK transport, selecting a Run policy, or initializing a key.
pub fn NativeLocalRetainedProductOpening::admit_connector_publication(
  self : Self,
  principal : String,
  clear_key : (Bytes) -> Unit,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let mut selected : (NativeLocalConfigurationSelection, String)? = None
  self
  .observe_product(
    (queries, _, installation, manifest, _) => {
      guard selected is Some((settings, authority)) &&
        settings.manifest == manifest.body else {
        return Err(SourceChanged)
      }
      queries
      .check_retained_configuration(settings, None)
      .map(_ => (installation, settings, authority))
    },
    prepare_publication=Some(() => {
      self
      .select_connector_publication_store(principal)
      .map(store => selected = Some(store))
    }),
  )
  .bind(original => {
    let (installation, settings, authority) = original
    let owner = self.acquisition
    guard owner.parent is Some(parent) else { return Err(CustodyLost) }
    self.resources.stage(@arena.HostRead, () => {
      open_native_retained_standard_content_evidence_key(
        parent,
        installation,
        authority,
        self.crypto,
        Some(owner),
      ).map(key => {
        clear_key(key)
        self.publication_store = Some(settings)
      })
    })
  })
  .bind(_ => self.check_connector_publication_current())
}

///|
pub fn NativeLocalRetainedProductOpening::check_connector_publication_current(
  self : Self,
  account_wire~ : Bytes? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.publication_store is Some(settings) &&
    self.physical is Some(original) &&
    self.acquisition.source_root is Some(source) else {
    return Err(CustodyLost)
  }
  if account_wire is Some(wire) && wire != original.account_original {
    return Err(CustodyLost)
  }
  self.resources.stage(@arena.HostRead, () => {
    let source_name = @host.client_local_product_sdk_settings().account
    let (account, generation) = match
      local_account_read(
        source,
        source_name,
        Some(original.source_generation.size),
        Some(value => self.resources.prepare_account_construction(value)),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard generation == original.source_generation &&
      account == original.account_original &&
      original.state.verify_generation(
        @host.client_local_journal_database_filename(),
        original.database,
      ) else {
      return Err(SourceChanged)
    }
    settings.check_source(source)
  })
}

///|
pub fn NativeLocalRetainedProductOpening::metadata_retained(
  self : NativeLocalRetainedProductOpening,
) -> Int64 {
  self.resources.metadata_retained()
}

///|
/// Bind the requested Source profile name to the original adopted selection.
pub fn NativeLocalRetainedProductOpening::matches_sdk_source_profile(
  self : Self,
  requested : String,
) -> Bool {
  self.operator_source is Some(source) &&
  source.originals.any(original => {
    let (name, _) = original.original_configuration()
    requested == name || requested == "./" + name
  })
}

///|
pub fn NativeLocalRetainedProductOpening::has_operator_site(
  self : Self,
) -> Bool {
  self.operator_source.bind(source => source.https_site()) is Some(_)
}

///|
pub fn NativeLocalRetainedProductOpening::has_operator_http_effect(
  self : Self,
) -> Bool {
  self.operator_settings is Some((settings, _, _)) &&
  settings.effect_http_installation is Some(_)
}

///|
/// Borrow the Model settings selected during the retained Operator opening.
pub fn NativeLocalRetainedProductOpening::operator_model_http_installations(
  self : NativeLocalRetainedProductOpening,
) -> ArrayView[LocalModelHttpInstallationSettings]? {
  self.operator_settings.bind(selected => {
    selected.0.model_http_installations.map(installations => installations[:])
  })
}

///|
pub fn NativeLocalRetainedProductOpening::operator_registered_model_installations(
  self : Self,
) -> ArrayView[LocalRegisteredModelInstallationSettings]? {
  self.operator_settings.bind(selected => {
    selected.0.model_registered_sdk_installations.map(installations => {
      installations[:]
    })
  })
}

///|
priv struct NativeLocalRetainedOperatorSelection {
  input : NativeLocalExistingAdoptionInput
  settings : LocalHostSettings
  environment : String
  environment_evidence : String
  body : Bytes
  host : NativeLocalOperatorHostOriginal?
  source : NativeLocalInstalledSources?
  model_configurations : Array[NativeLocalModelConfigurationSelection]?
  model_authorization : NativeLocalModelAuthorizationOriginal?
  effect_review_readers : Array[String]
}

///|
// Only an installed Model-capable SDK drive can select these originals.
// Operator data does not select the drive or grant Reviewer authority.
fn retained_operator_model_authorization_file(
  settings : LocalHostSettings,
  model_http_limits : @environment.Limits?,
) -> Result[String?, NativeLocalAdoptionIssue] {
  guard settings.selected_model_installation_count() > 0 else {
    return Ok(None)
  }
  guard model_http_limits is Some(_) &&
    settings.model_authorization_file is Some(file) &&
    settings.installation_files.contains(file) else {
    return Err(Journal(UnsupportedPreparation))
  }
  Ok(Some(file))
}

///|
fn NativeLocalRetainedProductOpening::operator_settings_funding(
  self : Self,
) -> ((Int64, Int64) -> Bool)? {
  let resources = self.resources
  Some((retained, execution) => {
    resources.prepare_account_construction({
      retained: {
        ..local_account_construction_zero,
        owned_wire_bytes: retained,
      },
      execution: {
        ..local_account_construction_zero,
        owned_wire_bytes: execution,
      },
    })
  })
}

///|
pub fn NativeLocalRetainedProductOpening::operator_request_limits(
  self : Self,
) -> @resources.LedgerLimits? {
  self.operator_limits
}

///|
fn NativeLocalRetainedProductOpening::select_operator_adoption(
  self : Self,
  name : String,
  operator_home : String,
  model_http_limits : @environment.Limits?,
) -> Result[NativeLocalRetainedOperatorSelection, NativeLocalAdoptionIssue] {
  guard self.acquisition.source_root is Some(root) else {
    return Err(CustodyLost)
  }
  let resources = self.resources
  let funding = self.operator_settings_funding()
  let prepare = Some(bytes => {
    resources.prepare_account_construction(
      local_account_file_read_construction(bytes, true),
    )
  })
  try {
    let (body, _) = retained_product_value(
      local_adoption_read(root, name, 65536L, prepare~),
    )
    let wire = @utf8.decode(body)
    let cursor = native_local_operator_settings_cursor(
      funding,
      wire,
      max_input_bytes=65536,
      max_nodes=8192,
    )
    let (settings, effect_review_readers) = admit_native_local_operator_with_effect_review_readers(
      cursor, name, funding,
    )
    let model_file = retained_product_value(
      retained_operator_model_authorization_file(settings, model_http_limits),
    )
    let (environment, evidence) = native_local_check_environment_selection(wire)
    let files = settings.selected_configuration_names(name, environment)
    let (model_configurations, model_authorization) = match model_file {
      None => (None, None)
      Some(file) => {
        guard model_http_limits is Some(limits) else {
          return Err(Journal(UnsupportedPreparation))
        }
        let count = settings.selected_model_installation_count().to_int64()
        let inventory = {
          ..local_account_construction_zero,
          record_headers: 2L + 2L * count,
          reference_slots: 2L + 7L * count,
          scalar_words: count,
        }
        guard resources.prepare_account_construction({
          retained: inventory,
          execution: inventory,
        }) else {
          return Err(ConfigurationLimit)
        }
        let (original, _) = retained_product_value(
          local_adoption_read(root, file, 65536L, prepare~),
        )
        (
          settings.selected_model_configurations(
            limits,
            system_ca_supported=self.runtime is Some(runtime) &&
              runtime.linked_manifest is Some(_),
          ),
          Some(
            prepare_native_local_model_authorization_original(
              settings,
              @utf8.decode(original),
              funding,
            ),
          ),
        )
      }
    }
    let originals = settings.admit_source_originals(
      name,
      file => {
        if file == name {
          body
        } else {
          retained_product_value(
            local_adoption_read_observed(root, file, None, prepare~),
          ).0
        }
      },
      funding?,
      retained_read=if self.settings is Some(_) { Some(self) } else { None },
    )
    let source = if originals.originals.is_empty() {
      None
    } else {
      Some(originals)
    }
    let input = retained_product_value(
      settings.retained_adoption_input(
        self.parent_path,
        self.parent_path + "/source",
        files,
      ),
    )
    let operator_host = if settings.initial_host_signing is Some(_) {
      let capture = retained_product_value(
        prepare_native_local_operator_host_capture_in_current_read_context(
          operator_home,
          [".config", "actql"],
          "host.json",
          false,
          self.diagnostic_ceiling,
          root_primitives?=self.root_primitives,
        ),
      )
      self.operator_host = Some(capture)
      Some(retained_product_value(capture.open()))
    } else {
      None
    }
    Ok({
      input,
      settings,
      environment,
      environment_evidence: evidence,
      body,
      host: operator_host,
      source,
      model_configurations,
      model_authorization,
      effect_review_readers,
    })
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
    NativeLocalOperatorSettingsIssue(
      "LocalSourceConfigurationByteLimit"
      | "LocalCommandPreparationLayoutUnavailable",
    ) => Err(ConfigurationLimit)
    NativeLocalOperatorSettingsIssue(_) => Err(CustodyLost)
    _ => Err(Encoding)
  }
}

///|
pub(all) struct NativeLocalConfiguredHttpsOpening {
  principal : String
  connection : String
  capacity_policy_cid : String?
  lookup_policy_cid : String?
  account_wire : Bytes
  ttl_ms : Double
  max_records : Int32
  max_snapshot_bytes : Int64
  max_retained_intent_bytes : Int64
}

///|
pub fn NativeLocalConfiguredHttpsOpening::scope(
  self : Self,
  state_parent : String,
) -> String {
  @host.client_configured_host_scope_cid(
    state_parent,
    self.principal,
    self.capacity_policy_cid,
    self.lookup_policy_cid,
  )
}

///|
pub(all) enum NativeLocalAdoptedSdkOpenIssue {
  AdoptedSdkObservation(NativeLocalAdoptionIssue)
  AdoptedSdkJournal(NativeLocalAdoptionCaptureIssue)
}

///|
/// Open the selected retained transport and bind its original Account under
/// the same Journal. The caller retains the physical owners from acquisition.
pub fn NativeLocalRetainedProductOpening::open_adopted_sdk_journal(
  self : Self,
  read_effective_account : (Bytes) -> Int32,
  retain_adoption : (NativeLocalAdoptionCapture) -> Unit,
  retain_journal : (NativeLocalJournalCapture) -> Unit,
  operator_home~ : String,
  source_profile~ : String?,
  require_mock~ : Bool,
  https~ : NativeLocalConfiguredHttpsOpening?,
  fresh_at~ : String? = None,
  protected_account~ : Bytes? = None,
  project~ : @host.ClientProjectConfiguration? = None,
  mock_project~ : (String, () -> String)? = None,
  operator_adoption~ : NativeLocalJournalAdoptionOpen? = None,
) -> Result[String?, NativeLocalAdoptedSdkOpenIssue] {
  if operator_adoption is Some(_) &&
    (
      protected_account is Some(_) ||
      https is Some(_) ||
      require_mock ||
      mock_project is Some(_) ||
      source_profile is Some(_) ||
      project is Some(_) ||
      fresh_at is None
    ) {
    return Err(AdoptedSdkObservation(InvalidInput))
  }
  if protected_account is Some(account) &&
    (
      account.is_empty() ||
      account.length() > 65536 ||
      https is Some(_) ||
      require_mock ||
      mock_project is Some(_) ||
      source_profile is Some(_) ||
      project is Some(_)
    ) {
    return Err(AdoptedSdkObservation(InvalidInput))
  }
  if mock_project is Some((root, clock)) {
    guard require_mock && https is None && source_profile is None else {
      return Err(AdoptedSdkObservation(UninstalledBootstrapProfile))
    }
    match self.prepare_sdk_mock_project(root, clock, project) {
      Ok(_) => ()
      Err(issue) => return Err(AdoptedSdkObservation(issue))
    }
  }
  let observed = match https {
    None =>
      self
      .observe(
        source_access=if source_profile is None {
          Some(SavedRunRead)
        } else {
          None
        },
      )
      .map(_ => None)
    Some(https) =>
      self
      .observe_configured_https_policy(
        https.principal,
        https.connection,
        https.scope(self.parent_path),
        https.account_wire,
      )
      .map(original => {
        original.map(policy => {
          let selection : NativeLocalConfiguredHttpsJournalSelection = {
            policy,
            ttl_ms: https.ttl_ms,
            max_records: https.max_records,
            max_snapshot_bytes: https.max_snapshot_bytes,
            max_retained_intent_bytes: https.max_retained_intent_bytes,
          }
          selection
        })
      })
  }
  let configured = match observed {
    Ok(value) => {
      if operator_adoption is Some(_) &&
        !(self.settings is Some((_, @host.OperatorProduct("config.json"), _))) {
        return Err(AdoptedSdkObservation(UninstalledBootstrapProfile))
      }
      if protected_account is Some(expected) {
        guard self.physical is Some(original) &&
          original.account_original == expected else {
          return Err(AdoptedSdkObservation(SourceChanged))
        }
      }
      value
    }
    Err(issue) if operator_adoption is Some(reopen) => {
      // The retained observation must stop at the missing state directory.
      // A damaged or partly initialized installation is never reissued.
      guard issue is Filesystem(GenerationMismatch) &&
        self.acquisition.parent is Some(parent) &&
        self.acquisition.root is None &&
        self.acquisition.root_acquisition is Some(missing_state) else {
        return Err(AdoptedSdkObservation(issue))
      }
      let eligible = self.resources.stage(@arena.HostRead, () => {
        guard parent.inspect_directory(
            @host.client_local_journal_state_directory(),
          )
          is Ok(None) else {
          return Ok(false)
        }
        missing_state
        .retry_cleanup()
        .map_err(issue => Filesystem(issue))
        .map(_ => {
          self.acquisition.root_acquisition = None
          true
        })
      })
      guard eligible is Ok(true) else {
        return Err(AdoptedSdkObservation(issue))
      }
      return self
        .capture_sdk_journal(
          @host.OperatorProduct("config.json"),
          "",
          read_effective_account,
          retain_adoption,
          operator_home,
          false,
          Some(@host.client_local_model_task_limits().bodies),
          None,
          Some(reopen),
        )
        .map(journal => {
          retain_journal(journal)
          None
        })
        .map_err(issue => AdoptedSdkJournal(issue))
    }
    Err(issue) if fresh_at is Some(at) &&
      https is None &&
      source_profile is None &&
      (!require_mock || self.mock_project is Some(_)) => {
      if self.mock_project is Some(original) && original.saved_only {
        return Err(AdoptedSdkObservation(CustodyLost))
      }
      if self.mock_project is Some(original) && original.explicit_output_policy {
        // A Project locator cannot add a policy to an existing Host or to
        // the implicit SDK genesis. Explicit adoption captures the original.
        return Err(AdoptedSdkObservation(UninstalledBootstrapProfile))
      }
      guard self.admit_fresh_sdk_installation(issue) else {
        return Err(AdoptedSdkObservation(issue))
      }
      self.attempted = false
      return self
        .open_initial_sdk_journal(
          at, protected_account, read_effective_account, retain_adoption,
        )
        .map(journal => {
          if journal.original_resources is Some(resources) {
            resources.mock_project = self.mock_project
          }
          retain_journal(journal)
          None
        })
        .map_err(issue => AdoptedSdkJournal(issue))
    }
    Err(issue) => return Err(AdoptedSdkObservation(issue))
  }
  self
  .open_sdk_journal(
    read_effective_account,
    retain_adoption,
    operator_home~,
    require_mock~,
    model_http_limits=Some(@host.client_local_model_task_limits().bodies),
    configured_https=configured,
  )
  .map_err(issue => AdoptedSdkJournal(issue))
  .bind(journal => {
    if journal.original_resources is Some(resources) {
      resources.mock_project = self.mock_project
    }
    retain_journal(journal)
    if source_profile is Some(profile) &&
      !self.matches_sdk_source_profile(profile) {
      return Err(AdoptedSdkObservation(SourceChanged))
    }
    if configured is Some(selection) {
      return Ok(
        Some(
          @host.client_local_node_values_installed_scope_cid(selection.policy),
        ),
      )
    }
    match https {
      None => Ok(None)
      Some(selection) =>
        journal
        .with_original_read(_ => {
          journal.bind_configured_https_operator_in_original_read(
            selection.principal,
            selection.connection,
            selection.account_wire,
          )
        })
        .bind(value => value)
        .map(scope => Some(scope))
        .map_err(issue => AdoptedSdkObservation(issue))
    }
  })
}

///|
fn NativeLocalRetainedProductOpening::admit_fresh_sdk_installation(
  self : Self,
  issue : NativeLocalAdoptionIssue,
) -> Bool {
  let acquisition = self.acquisition
  match (issue, acquisition.parent) {
    (Filesystem(RootOpen(_)), None) if self.root_primitives is Some(filesystem) =>
      self.resources.stage(@arena.HostRead, () => {
        guard (filesystem.name_info)(self.parent_path) is Ok(None) else {
          return Ok(false)
        }
        acquisition.retry_cleanup().map(_ => true)
      })
      is Ok(true)
    (Filesystem(GenerationMismatch), Some(root)) if acquisition.root is None &&
      acquisition.root_acquisition is Some(missing_state) =>
      self.resources.stage(@arena.HostRead, () => {
        // One name disproves freshness. Leave that installation untouched.
        let empty : Result[
          Result[Unit, Unit],
          @filesystem.NativeFilesystemIssue,
        ] = root.scan_file_names(0L, _ => Ok(()))
        guard empty is Ok(Ok(_)) else { return Ok(false) }
        missing_state
        .retry_cleanup()
        .map_err(issue => Filesystem(issue))
        .map(_ => {
          acquisition.root_acquisition = None
          true
        })
      })
      is Ok(true)
    _ => false
  }
}

///|
/// The existing HTTPS installation's selected policy and Journal limits.
pub(all) struct NativeLocalConfiguredHttpsJournalSelection {
  policy : @host.ClientLocalNodeValuesInstalledPolicy
  ttl_ms : Double
  max_records : Int32
  max_snapshot_bytes : Int64
  max_retained_intent_bytes : Int64
}

///|
/// Transfer the already opened Journal and verified Root to the ordinary SDK
/// adoption. This remains under the existing crossed Read/SQL owner.
pub fn NativeLocalRetainedProductOpening::open_sdk_journal(
  self : Self,
  read_effective_account : (Bytes) -> Int32,
  retain : (NativeLocalAdoptionCapture) -> Unit,
  operator_home~ : String = "",
  require_mock~ : Bool = false,
  model_http_limits~ : @environment.Limits? = None,
  configured_https~ : NativeLocalConfiguredHttpsJournalSelection? = None,
) -> Result[NativeLocalJournalCapture, NativeLocalAdoptionCaptureIssue] {
  guard self.settings is Some((_, role, custody_cid)) else {
    return Err(AdoptionOriginal(UninstalledBootstrapProfile))
  }
  self.capture_sdk_journal(
    role,
    custody_cid,
    read_effective_account,
    retain,
    operator_home,
    require_mock,
    model_http_limits,
    configured_https,
    None,
  )
}

///|
fn NativeLocalRetainedProductOpening::capture_sdk_journal(
  self : Self,
  role : @host.ClientLocalRetainedProductSettings,
  custody_cid : String,
  read_effective_account : (Bytes) -> Int32,
  retain : (NativeLocalAdoptionCapture) -> Unit,
  operator_home : String,
  require_mock : Bool,
  model_http_limits : @environment.Limits?,
  configured_https : NativeLocalConfiguredHttpsJournalSelection?,
  initial_operator : NativeLocalJournalAdoptionOpen?,
) -> Result[NativeLocalJournalCapture, NativeLocalAdoptionCaptureIssue] {
  guard !self.sdk_adoption_started else {
    return Err(AdoptionOriginal(UninstalledBootstrapProfile))
  }
  let configured_account = match configured_https {
    None => None
    Some(https) => {
      guard !require_mock &&
        role is (@host.SdkProduct(_) | @host.SdkEffectProduct(_)) &&
        self.physical is Some(physical) &&
        https.policy.configured_https_adoption_account(
          physical.account,
          custody_cid,
        )
        is Some(account) else {
        return Err(AdoptionOriginal(ForeignAccount))
      }
      Some(account)
    }
  }
  if require_mock &&
    !(self.physical is Some(original) &&
    original.account.bootstrap_profile() ==
    Some(@authorization.local_mock_profile_identity())) {
    return Err(AdoptionOriginal(UninstalledBootstrapProfile))
  }
  self.sdk_adoption_started = true
  self.configured_https_policy = configured_https.map(https => https.policy)
  let roles = @host.client_local_product_sdk_settings()
  let parent = self.parent_path
  let resources = self.resources
  let prepared = resources.stage(@arena.HostRead, () => {
    let construction = Some(value => {
      resources.prepare_account_construction(value)
    })
    if initial_operator is Some(_) {
      let opening = CurrentOriginalReadRoots(
        self.diagnostic_ceiling,
        self.root_primitives,
      )
      let source_root = match
        local_adoption_open_private_root(
          parent + "/source",
          Some(self.acquisition),
          root_opening=opening,
        ) {
        Ok(root) => root
        Err(issue) => return Err(issue)
      }
      self.acquisition.source_root = Some(source_root)
    }
    let operator = match role {
      @host.OperatorProduct(name) =>
        match
          self.select_operator_adoption(name, operator_home, model_http_limits) {
          Ok(value) => Some(value)
          Err(issue) => return Err(issue)
        }
      _ => None
    }
    let (input, operator_host, initialization) = match operator {
      Some(value) => (value.input, value.host, WithOperationCustody)
      None => {
        let input = native_local_sdk_adoption_input(
          parent,
          parent + "/source",
          roles,
        )
        let input = match configured_account {
          Some(account_id) => { ..input, account_id, }
          None => input
        }
        (input, None, SharedGenesis)
      }
    }
    let effect_http = operator.bind(value => {
      value.settings.effect_http_installation
    })
    let source_originals = operator.bind(value => value.source)
    let environment_file = operator.map(value => value.environment)
    let model_configurations = operator.bind(value => value.model_configurations)
    let model_authorization = operator.bind(value => value.model_authorization)
    let selected = if initial_operator is Some(_) {
      prepare_native_local_initial_adoption_capture_in_current_read_context(
        input,
        self.crypto,
        self.diagnostic_ceiling,
        root_primitives?=self.root_primitives,
        effect_http~,
        construction~,
        source_originals~,
        environment_file~,
        model_configurations~,
        model_authorization~,
      )
    } else {
      prepare_native_local_existing_adoption_capture_in_current_read_context(
        input,
        self.crypto,
        self.diagnostic_ceiling,
        root_primitives?=self.root_primitives,
        effect_http~,
        construction~,
        source_originals~,
        environment_file~,
        model_configurations~,
        model_authorization~,
      )
    }
    let adoption = match selected {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    retain(adoption)
    if adoption
      .open(
        construction~,
        operator_host~,
        canonical_journal=true,
        journal_open=Some(self.journal_open),
        journal_adoption_open=initial_operator,
        retained_sdk_read=operator is None && configured_account is None,
        read_effective_account~,
        retained_product=if initial_operator is None {
          Some(self)
        } else {
          None
        },
        selected_calendar=operator is Some(value) &&
          value.settings.calendar_table is Some(_),
        initialization~,
      )
      .issue()
      is Some(issue) {
      return match issue {
        AdoptionOriginal(issue) => Err(issue)
        _ => Ok(Err(issue))
      }
    }
    let (ttl, records, bytes, intent_bytes) = match
      (role, operator, configured_https) {
      (@host.OperatorProduct(name), Some(selection), None) => {
        guard adoption.original_session() is Some(session) else {
          return Err(CustodyLost)
        }
        match session.selected_configuration(name) {
          Ok(original) if original == selection.body => ()
          Ok(_) => return Err(SourceChanged)
          Err(issue) => return Err(issue)
        }
        if selection.source is Some(source) {
          for original in source.originals {
            let (name, bytes) = original.original_configuration()
            match session.selected_configuration(name) {
              Ok(original) if original == bytes => ()
              Ok(_) => return Err(SourceChanged)
              Err(issue) => return Err(issue)
            }
          }
        }
        if selection.model_authorization is Some(authorization) {
          let (file, body) = authorization.selected_file()
          match session.selected_configuration(file) {
            Ok(original) if original == body => ()
            Ok(_) => return Err(SourceChanged)
            Err(issue) => return Err(issue)
          }
        }
        let settings = selection.settings
        let run = match settings.run_file {
          None => None
          Some(file) => {
            let body = match session.selected_configuration(file) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let installed = self.runtime.bind(owner => {
              owner.installed_assets().to_option().map(pair => pair.1)
            })
            let admitted = NativeLocalOperatorRunOriginal::admit(
              file,
              body,
              installed~,
              funding=self.operator_settings_funding(),
            ) catch {
              @utf8.Malformed(_) => return Err(Encoding)
              _ => return Err(ConfigurationLimit)
            }
            match admitted {
              Ok(original) => Some(original)
              Err(_) => return Err(CustodyLost)
            }
          }
        }
        match
          session.retain_operator_configuration(
            name,
            selection.body,
            settings,
            selection.environment,
            selection.environment_evidence,
            run,
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        self.operator_limits = run.map(original => {
          original.installation.request_limits
        })
        self.operator_settings = session.operator_settings
        self.effect_review_readers = selection.effect_review_readers
        self.operator_source = selection.source
        (settings.ttl_ms, settings.record_limit, settings.snapshot_bytes, None)
      }
      (_, None, Some(https)) =>
        (
          https.ttl_ms,
          https.max_records,
          https.max_snapshot_bytes,
          Some(https.max_retained_intent_bytes),
        )
      _ =>
        (
          roles.journal_ttl_ms,
          roles.journal_record_limit,
          roles.journal_snapshot_bytes,
          None,
        )
    }
    let signing_installations = operator
      .bind(value => value.model_authorization)
      .map(value => value.signing_installations())
      .unwrap_or([])
    if initial_operator is Some(_) && operator is Some(selection) {
      guard adoption.original_session() is Some(session) else {
        return Err(CustodyLost)
      }
      if selection.settings.reviewer_file is Some(file) {
        guard session.selected_configuration(file) is Ok(body) &&
          body.length() <= 8192 else {
          return Err(CustodyLost)
        }
        let text = @utf8.decode(body) catch { _ => return Err(Encoding) }
        guard admit_native_local_effect_reviewer_selection(text) is Ok(_) else {
          return Err(CustodyLost)
        }
      }
      guard self.runtime is Some(runtime) &&
        runtime.original_manifest_wire() is Ok(expected) &&
        session.selected_configuration("runtime.json") is Ok(original) &&
        original == @utf8.encode(expected) else {
        return Err(SourceChanged)
      }
      let material = match
        session.create_initial_signing_material(
          self.crypto,
          host_signing_subject=selection.settings.initial_host_signing,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue.issue())
      }
      return Ok(
        adoption.capture_initial_journal_with_original_resources(
          resources.host,
          resources.pair,
          resources.read,
          material,
          @host.client_local_default_signing_bootstrap_policy(),
          ttl,
          records,
          bytes,
          metadata_retained=resources.metadata_retained(),
          signing_installations~,
        ),
      )
    }
    Ok(
      adoption.capture_journal_with_original_resources(
        resources.host,
        resources.pair,
        resources.read,
        ttl,
        records,
        bytes,
        max_retained_intent_bytes?=intent_bytes,
        metadata_retained=resources.metadata_retained(),
        signing_installations~,
      ),
    )
  })
  match prepared {
    Ok(Ok(journal)) => {
      if journal.open().issue() is Some(issue) {
        return Err(AdoptionJournal(issue))
      }
      if initial_operator is Some(_) &&
        journal.retained_operator_settings() is Some((settings, _, _)) &&
        settings.model_http_installations is Some(selected) {
        let adopted = journal
          .with_original_read(_ => {
            journal
            .read_original_model_http_configurations(
              selected[:],
              @host.client_local_model_task_limits(),
            )
            .map_err(issue => {
              match issue {
                Original(cause) => cause
                _ => CustodyLost
              }
            })
            .bind(configurations => {
              journal.adopt_model_http_configurations_in_original_read(
                configurations,
              )
            })
          })
          .bind(result => result)
        if adopted is Err(issue) {
          return Err(AdoptionJournal(JournalAdoption(issue)))
        }
      }
      Ok(journal)
    }
    Ok(Err(issue)) => Err(issue)
    Err(issue) => Err(AdoptionOriginal(issue))
  }
}

///|
pub fn NativeLocalRetainedProductOpening::close(
  self : NativeLocalRetainedProductOpening,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.resources
  .finish_pending_leave()
  .bind(_ => {
    self.close_sdk_mock_project().bind(_ => self.close_retained_roots())
  })
}

///|
/// Finish the retained route's pending scope before returning the adoption.
/// The adoption owns the actual Journal and keeps responsibility for retries.
fn[E] close_original_local_installation(
  retained : NativeLocalRetainedProductOpening?,
  adoption : NativeLocalAdoptionCapture?,
  with_read_cleanup : (() -> Result[Unit, E]) -> Result[Unit, E],
  map_issue : (NativeLocalHostCloseIssue) -> E,
) -> Result[Unit, E] {
  let returned = match retained {
    Some(original) =>
      original.resources
      .finish_pending_leave()
      .bind(_ => original.close_sdk_mock_project())
    None => Ok(())
  }
  returned
  .map_err(issue => map_issue(Installation(AdoptionOriginal(issue))))
  .bind(_ => {
    guard adoption is Some(original) else { return Ok(()) }
    let journal_captured = original.original_journal() is Some(_)
    let close_adoption = () => {
      native_timing_begin(19)
      defer native_timing_end(19)
      match original.close().issue() {
        Some(issue) =>
          Err(
            map_issue(
              if journal_captured {
                Installation(issue)
              } else {
                UnopenedAdoption(issue)
              },
            ),
          )
        None => Ok(())
      }
    }
    // Once captured, the Journal borrows its own Read for cleanup. Before
    // capture, the adoption still needs its original Read to return roots.
    if journal_captured {
      close_adoption()
    } else if retained is Some(opening) {
      opening.resources
      .stage(@arena.HostRead, () => Ok(close_adoption()), cleanup=true)
      .map_err(issue => map_issue(Installation(AdoptionOriginal(issue))))
      .bind(result => result)
    } else {
      with_read_cleanup(close_adoption)
    }
  })
  .bind(_ => {
    match retained {
      Some(original) =>
        original
        .close_retained_roots()
        .map_err(issue => map_issue(Installation(AdoptionOriginal(issue))))
      None => Ok(())
    }
  })
}

///|
fn NativeLocalRetainedProductOpening::close_retained_roots(
  self : NativeLocalRetainedProductOpening,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let returned = if self.db is None && self.db_failure is None {
    Ok(())
  } else {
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
  }
  returned
  .bind(_ => {
    guard self.initial_product is Some(product) else { return Ok(()) }
    self.resources.stage(
      @arena.HostRead,
      () => product.close().map(_ => self.initial_product = None),
      cleanup=true,
    )
  })
  .bind(_ => {
    if self.operator_host is None &&
      self.acquisition.root is None &&
      self.acquisition.parent is None &&
      self.acquisition.source_root is None &&
      self.acquisition.root_acquisition is None {
      return Ok(())
    }
    self.resources.stage(
      @arena.HostRead,
      () => {
        if self.operator_host is Some(operator) {
          match operator.close() {
            Ok(_) => self.operator_host = None
            Err(issue) => return Err(issue)
          }
        }
        self.acquisition.retry_cleanup()
      },
      cleanup=true,
    )
  })
}

///|
pub(all) enum NativeLocalHostCloseIssue {
  Installation(NativeLocalAdoptionCaptureIssue)
  UnopenedAdoption(NativeLocalAdoptionCaptureIssue)
  Runtime(NativeLocalPackagedRuntimeIssue)
  Crypto(@crypto.NativeSignatureIssue)
  Read(@arena.InstalledArenaPinnedLocalReadIssue)
  ReadDomains(@arena.InstalledArenaPinnedLocalReadIssue)
}

///|
/// Retire the installation, Runtime and original Read in their owning order.
/// Read each child from its owner in its close stage. Keeping installation
/// or Runtime aliases in the outer call can retain charged Read storage.
pub fn[E] close_original_local_host(
  installation : () -> (
    NativeLocalRetainedProductOpening?,
    NativeLocalAdoptionCapture?,
  ),
  runtime : () -> NativeLocalPackagedRuntime?,
  read : @arena.InstalledArenaPinnedLocalRead?,
  map_issue : (NativeLocalHostCloseIssue) -> E,
  crypto? : @crypto.Library,
  with_read_cleanup~ : (() -> Result[Unit, E]) -> Result[Unit, E] = close => {
    close()
  },
  return_read_children~ : () -> Result[Unit, E] = () => Ok(()),
  after_installation~ : () -> Unit = () => (),
  after_runtime~ : () -> Unit = () => (),
  after_read~ : () -> Unit = () => (),
) -> Result[Unit, E] {
  close_original_local_host_in_order(
    () => {
      let (retained, adoption) = installation()
      close_original_local_installation(
        retained, adoption, with_read_cleanup, map_issue,
      ).map(_ => after_installation())
    },
    () => {
      guard runtime() is Some(original) else { return Ok(()) }
      native_timing_begin(18)
      defer native_timing_end(18)
      original
      .close()
      .map_err(issue => map_issue(Runtime(issue)))
      .map(_ => after_runtime())
    },
    () => {
      if crypto is Some(library) && library.close_checked() is Err(issue) {
        return Err(map_issue(Crypto(issue)))
      }
      return_read_children().bind(_ => {
        guard read is Some(original) else { return Ok(()) }
        original
        .return_read()
        .map_err(issue => map_issue(Read(issue)))
        .bind(_ => {
          after_read()
          original
          .close_domains()
          .map_err(issue => map_issue(ReadDomains(issue)))
        })
      })
    },
  )
}

///|
fn[E] close_original_local_host_in_order(
  close_installation : () -> Result[Unit, E],
  close_runtime : () -> Result[Unit, E],
  close_read : () -> Result[Unit, E],
) -> Result[Unit, E] {
  close_installation().bind(_ => close_runtime()).bind(_ => close_read())
}
