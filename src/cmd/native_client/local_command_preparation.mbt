///|
// Selected by the trusted installer before its first covered acquisition. The
// complete simultaneous candidate is separate from the Crypto-only selection;
// none of these declarations provides business execution or permission.
priv struct LocalCommandPreparationProfile {
  source : String
  recipe : Bytes
  arena_bytes : Int64
  control_bytes : Int64
  host_limits : @initial_resources.LedgerLimits
  read_domain_bytes : Int64
  read_domain_limits : @initial_resources.LedgerLimits
  sqlite_domain_bytes : Int64
  sqlite_domain_limits : @initial_resources.LedgerLimits
  read_budget : @initial_arena.InstalledArenaOriginalReadBudget
  consumer_retained_bytes : Int64
  consumer_execution_bytes : Int64
  sqlite_heap_bytes : Int64
  crypto_heap_bytes : Int64
  diagnostic_ceiling : Int32
  native_storage : LocalCommandNativeStorageBounds
}

///|
priv enum LocalCommandPreparationIssue {
  CommandInvalidProfile
  CommandNativeStorage(LocalCommandNativeStorageIssue)
  CommandUnavailable
  CommandBusinessCapacity
  CommandBusinessPureInputs(@local_host.NativeLocalInstalledPureInputsIssue)
  CommandRequestPreparation(@local_values.ClientRequestPreparationIssue)
  CommandHost(@initial_bootstrap.NativeBootstrapIssue)
  CommandDomain(@initial_bootstrap.NativeBackedExecutionIssue)
  CommandRead(@initial_arena.InstalledArenaOriginalReadIssue)
  CommandRetainedExecution(@initial_arena.InstalledArenaRetainedExecutionIssue)
  CommandStoreOperation(@local_host.NativeLocalStoreOperationIssue)
  CommandSavedEffectRefusal(@wire_policy.SavedEffectApplicationRefusal)
  CommandSavedResolution(@local_host.NativeLocalSavedEffectResolutionIssue)
  CommandBusinessChildren
  CommandSavedFileResource(@initial_resources.LedgerIssue)
  CommandSavedFileEntry(@initial_arena.InstalledArenaNonModelWorkEntryIssue)
  CommandSavedFileResume(@local_host.NativeLocalInitialHostAttestationIssue)
  CommandSavedEffectPublication(
    @local_host.NativeLocalSavedEffectPublicationIssue,
  )
  CommandSavedEffectOutput(@local_publication.NativePublicationOutputIssue)
  CommandSavedEffectCompletion(@local_host.NativeFileEffectEvidenceIssue)
  CommandBusinessSource(@row_file.NativeRelationFileIssue)
  CommandBusinessSourceIdentity(
    @local_host.NativeLocalEffectSourceIdentityIssue,
  )
  CommandBusinessModel(@local_host.NativeClientMockModelIssue)
  CommandBusinessModelHttp(@local_host.NativeClientModelHttpIssue)
  CommandBusinessModelGraph(@local_values.ClientRequestProgramPlanIssue)
  CommandBusinessModelPlan(@local_values.ClientInstalledManagedRunIssue)
  CommandBusinessQueryPlan(@local_values.ClientRequestProgramPlanIssue)
  CommandBusinessQueryRequirement(@local_values.ClientLocalQueryIssue)
  CommandBusinessQueryRow(@row_host.RowHostIssue)
  CommandBusinessQueryCapture(@local_values.ClientInstalledManagedRunIssue)
  CommandBusinessEffectProposals(LocalNativeMockEffectProposalIssue)
  CommandBusinessEffectAcceptance(
    @local_host.NativeClientSubmittedEffectMaterialsIssue,
  )
  CommandBusinessEffectStart(@local_host.NativeClientSourceWorkIssue)
  CommandBusinessPublication
  CommandBusinessStore(@local_store.NativePublicationStoreIssue)
  CommandRunObservationPending
  CommandRunObservationStore(@local_store.NativePublicationStoreIssue)
  CommandBusinessResult(@local_result.NativeResultAccessIssue)
  CommandBusinessFileOutput(@local_host.NativeLocalReadBindingIssue)
  CommandSqlite(@initial_arena.InstalledArenaSqliteIssue)
  CommandPair(@initial_arena.InstalledArenaLocalHostResourcesIssue)
  CommandRuntime(@local_host.NativeLocalPackagedRuntimeIssue)
  CommandComponent(@initial_arena.InstalledArenaCryptoIssue)
  CommandReadCrypto(@initial_arena.InstalledArenaLocalHostCryptoIssue)
  CommandSignature(@local_crypto.NativeSignatureIssue)
  CommandJournal(@local_host.NativeLocalJournalCaptureIssue)
  CommandAdoption(@local_host.NativeLocalAdoptionIssue)
  CommandCapture(@local_host.NativeLocalAdoptionCaptureIssue)
  CommandApplication(String)
  CommandProjectMock(LocalProjectMockModelIssue)
  CommandFilesystem(@files.NativeBoundedTextIssue)
  CommandFilesystemCleanup(@local_filesystem.NativeFilesystemIssue)
  CommandRemoteHttpCleanup
}

///|
priv suberror LocalCommandPreparationStop {
  LocalCommandPreparationStop(LocalCommandPreparationIssue)
}

///|
fn[T] command_preparation_value(
  result : Result[T, LocalCommandPreparationIssue],
) -> T raise LocalCommandPreparationStop {
  match result {
    Ok(value) => value
    Err(issue) => raise LocalCommandPreparationStop(issue)
  }
}

///|
// A caller retention record in the existing installer, not a replacement
// Host/Journal/Resource Owner. Publish this original before acquiring anything.
priv struct LocalCommandPreparationOriginal {
  profile : LocalCommandPreparationProfile
  native_storage : LocalCommandNativeStorageQuote
  business : LocalCommandBusinessOriginal?
  extent_diagnostics : Bool
  mut read_inventory_recorded : Bool
  mut business_inventory_recorded : Bool
  mut run_observation : LocalCommandRunObservationOriginal?
  mut registered_effect_stop : (
    @local_host.NativeLocalSavedEffectAnswer,
    @local_host.NativeLocalCheckpointSelection,
  )?
  mut project : LocalProjectConfiguration?
  file : @local_host.NativeLocalFileRun
  http_sources : @local_host.NativeLocalHttpSourceCleanup
  cancellation_recovery : Ref[String?]
  mut host : @initial_arena.InstalledArenaHost?
  mut original_read_owner : @initial_arena.InstalledArenaPinnedLocalRead?
  mut backing_scope : @initial_arena.InstalledArenaBackingBorrow?
  mut backing_entered : Bool
  mut read_domain : @initial_arena.InstalledArenaDomain?
  mut sqlite_domain : @initial_arena.InstalledArenaDomain?
  mut read : @initial_arena.InstalledArenaOriginalRead?
  // Retain the original joined Read consumer until its existing cleanup ACK.
  mut _retained_consumer : @initial_arena.InstalledArenaOriginalReadConsumer?
  mut sqlite : @initial_arena.InstalledArenaSqliteLibrary?
  mut pair : @initial_arena.InstalledArenaLocalHostResources?
  mut runtime : @local_host.NativeLocalPackagedRuntime?
  mut crypto_path : String
  mut crypto_member : @local_filesystem.NativeObservedComponentMember?
  mut component : @initial_arena.InstalledArenaCryptoComponent?
  mut outer_library : @local_crypto.Library?
  mut inner_library : @local_crypto.Library?
  mut operator_host : @local_host.NativeLocalOperatorHostCapture?
  mut operator_host_wire : String?
  mut product : @local_host.NativeLocalProductConfigurationCapture?
  mut initial_product_selected : Bool
  mut adoption : @local_host.NativeLocalAdoptionCapture?
  mut retained_product : @local_host.NativeLocalRetainedProductOpening?
  mut publication_entrance_parent : @local_filesystem.Root?
  mut publication_entrance_parent_failure : @local_filesystem.NativeRootOpenFailure?
  mut publication_entrance : @local_store.NativePublicationStoreEntrance?
  mut publication_entrance_failure : @local_store.NativePublicationStoreOpenFailure?
  mut product_parent : @local_filesystem.Root?
  mut product_parent_failure : @local_filesystem.NativeRootOpenFailure?
  mut selected_root : @local_filesystem.Root?
  mut selected_root_failure : @local_filesystem.NativeRootOpenFailure?
  mut journal : @local_host.NativeLocalJournalCapture?
  mut journal_read_open : Bool
  mut reply_outcome : Result[String, String]?
  mut run_reply : LocalRunReply?
  mut read_failure : @files.NativeBoundedTextFailure?
  mut remote_http : RemoteHttpOriginal?
  // Actual escaping metadata prefix, not completed constructor scratch.
  mut metadata_retained : Int64
  mut phase_open : Bool
  mut standalone_cleanup_open : Bool
  mut primary : LocalCommandPreparationIssue?
  mut closing : Bool
  mut closed : Bool
  mut cleanup_stage : String
}

///|
fn prepare_local_command_preparation_original(
  profile : LocalCommandPreparationProfile,
  business~ : LocalCommandBusinessProfile? = None,
) -> Result[LocalCommandPreparationOriginal, LocalCommandPreparationIssue] {
  if profile.source.length() != 40 ||
    profile.recipe.length() != 32 ||
    profile.arena_bytes <= 0L ||
    profile.control_bytes <= 0L ||
    profile.read_domain_bytes <= 0L ||
    profile.sqlite_domain_bytes <= 0L ||
    profile.read_domain_bytes > profile.arena_bytes ||
    profile.sqlite_domain_bytes >
    profile.arena_bytes - profile.read_domain_bytes ||
    profile.read_domain_limits.execution_bytes > profile.read_domain_bytes ||
    profile.sqlite_domain_limits.execution_bytes > profile.sqlite_domain_bytes ||
    profile.consumer_retained_bytes <= 0L ||
    profile.consumer_execution_bytes <= 0L ||
    profile.crypto_heap_bytes <= 0L ||
    profile.sqlite_heap_bytes <= 0L ||
    profile.diagnostic_ceiling <= 0 ||
    profile.diagnostic_ceiling > 4096 {
    return Err(CommandInvalidProfile)
  }
  if business is Some(candidate) {
    match candidate.kind {
      SourceFreeCompute | SavedEffectApply => {
        let required = @initial_bootstrap.execution_domain_necessary_bytes(
          candidate.domain_bytes,
          candidate.payload_facility_bytes,
        )
        if candidate.domain_bytes <= 0L ||
          candidate.payload_facility_bytes <= 0L ||
          profile.control_bytes >
          profile.arena_bytes -
          profile.read_domain_bytes -
          profile.sqlite_domain_bytes ||
          candidate.domain_bytes >
          profile.arena_bytes -
          profile.read_domain_bytes -
          profile.sqlite_domain_bytes -
          profile.control_bytes ||
          candidate.limits.retained_bytes < 0L ||
          candidate.limits.execution_bytes < 0L ||
          candidate.limits.retained_bytes > candidate.payload_facility_bytes ||
          candidate.limits.execution_bytes >
          candidate.payload_facility_bytes - candidate.limits.retained_bytes ||
          required <= 0L ||
          required > candidate.domain_bytes {
          return Err(CommandInvalidProfile)
        }
      }
      SavedResultRead =>
        if candidate.domain_bytes != 0L ||
          candidate.payload_facility_bytes != 0L ||
          candidate.limits.planning_work != 0 ||
          candidate.limits.attempts != 0 ||
          candidate.limits.holdings != 0 ||
          candidate.limits.transfer_bytes != 0L ||
          candidate.limits.retained_bytes != 0L ||
          candidate.limits.execution_bytes != 0L {
          return Err(CommandInvalidProfile)
        }
    }
  }
  let native_storage = match quote_local_command_native_storage(profile) {
    Err(issue) => return Err(CommandNativeStorage(issue))
    Ok(value) => value
  }
  match require_native_command_platform_original() {
    Err(issue) => return Err(CommandNativeStorage(issue))
    Ok(_) => ()
  }
  let file = @local_host.NativeLocalFileRun::new()
  Ok({
    profile,
    native_storage,
    extent_diagnostics: @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1"),
    read_inventory_recorded: false,
    business_inventory_recorded: false,
    run_observation: None,
    registered_effect_stop: None,
    project: None,
    file,
    http_sources: @local_host.NativeLocalHttpSourceCleanup::new(),
    cancellation_recovery: Ref(None),
    business: business.map(candidate => {
      profile: candidate,
      selected_profile: None,
      domain: None,
      execution: None,
      operation: None,
      request_input: None,
      request_intent: None,
      request_intake_units: 0L,
      request_read_failure: None,
      request_initial: None,
      request_parent: None,
      request_body: None,
      request_run: None,
      scheduled_terminal_content: None,
      terminal_content_selected: false,
      terminal_content_custody: None,
      file,
      file_publication_failure: None,
      request_retiring: false,
      model_work: [],
      effect_model: None,
      model_run: None,
      values_work: None,
      values_failure: None,
      store: None,
      store_failure: None,
      store_parent: None,
      store_parent_failure: None,
      store_root: None,
      store_root_failure: None,
      store_root_operation: None,
      publication_publisher: None,
      _retained_publication_service: None,
      publication_results: None,
      publication_pending: None,
      publication_failure: None,
      _retained_publication_commit_failure: None,
      _retained_publication_cleanup_failure: None,
      publication_attempted: false,
      publication_result: None,
      run_receipt_original: None,
      publication_retired: false,
      result_binding: None,
      result_service: None,
      result_session: None,
      result_sink: None,
      result_refusal: None,
      result_cleanup_issue: None,
      active: false,
    }),
    host: None,
    original_read_owner: None,
    backing_scope: None,
    backing_entered: false,
    read_domain: None,
    sqlite_domain: None,
    read: None,
    _retained_consumer: None,
    sqlite: None,
    pair: None,
    runtime: None,
    crypto_path: "",
    crypto_member: None,
    component: None,
    outer_library: None,
    inner_library: None,
    operator_host: None,
    operator_host_wire: None,
    product: None,
    initial_product_selected: false,
    adoption: None,
    retained_product: None,
    publication_entrance_parent: None,
    publication_entrance_parent_failure: None,
    publication_entrance: None,
    publication_entrance_failure: None,
    product_parent: None,
    product_parent_failure: None,
    selected_root: None,
    selected_root_failure: None,
    journal: None,
    journal_read_open: false,
    reply_outcome: None,
    run_reply: None,
    read_failure: None,
    remote_http: None,
    metadata_retained: 0L,
    phase_open: false,
    standalone_cleanup_open: false,
    primary: None,
    closing: false,
    closed: false,
    cleanup_stage: "not-started",
  })
}

///|
fn LocalCommandPreparationOriginal::retain_primary(
  self : LocalCommandPreparationOriginal,
  issue : LocalCommandPreparationIssue,
) -> Unit {
  if self.primary is None {
    self.primary = Some(issue)
  }
}

///|
// Only the one physical constructor is attempted. Every partial domain/read/
// Library is retained before the next call; a failure does not select a retry.
fn LocalCommandPreparationOriginal::acquire(
  self : LocalCommandPreparationOriginal,
  root : String,
  source : String,
  platform : String,
  manifest_digest : String,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.host is Some(_) ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    source != self.profile.source {
    return Err(CommandUnavailable)
  }
  let result = match self.acquire_physical_read() {
    Err(issue) => Err(issue)
    Ok(_) => self.acquire_runtime(root, source, platform, manifest_digest)
  }
  if result is Err(issue) {
    self.retain_primary(issue)
  }
  result
}

///|
// Called only after the bounded original Command parse returns successfully.
// Help, version and parse failure must never construct this physical original.
fn LocalCommandPreparationOriginal::acquire_physical_read(
  self : LocalCommandPreparationOriginal,
  remote_budget~ : @initial_arena.InstalledArenaOriginalReadBudget? = None,
) -> Result[Unit, LocalCommandPreparationIssue] {
  native_timing_begin(9)
  defer native_timing_end(9)
  if self.host is Some(_) ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) {
    return Err(CommandUnavailable)
  }
  try {
    let profile = self.profile
    // Verify the initial Read's processing budget before opening the original.
    let read_budget = match remote_budget {
      Some(budget) => budget
      None => command_preparation_option(self.initial_read_budget())
    }
    let _ = command_preparation_value(
      native_storage_sum([
        read_budget.bootstrap_retained,
        read_budget.bootstrap_execution,
        read_budget.workspace_execution,
        read_budget.read_retained,
        read_budget.read_execution,
      ]).map_err(issue => CommandNativeStorage(issue)),
    )
    let read_domain_bytes = profile.read_domain_bytes
    // The standard provider uses the complete declared limit for accounting.
    // No amount sized by that limit is allocated at startup.
    let (arena_bytes, selected_control_bytes) = if remote_budget is Some(_) {
      let (bytes, control) = command_preparation_option(
        local_command_backing_layout(read_domain_bytes),
      )
      if bytes > profile.arena_bytes {
        return Err(CommandInvalidProfile)
      }
      (bytes, control)
    } else {
      (profile.arena_bytes, profile.control_bytes)
    }
    let host = command_preparation_value(
      @initial_arena.prepare_installed_arena_host(
        profile.source,
        profile.recipe,
        1L,
        arena_bytes,
        profile.host_limits,
        if remote_budget is Some(_) {
          selected_control_bytes
        } else {
          profile.control_bytes
        },
        journal_shared_wal_bytes=if remote_budget is Some(_) {
          0L
        } else {
          self.native_storage.journal_shared_wal_bytes
        },
      ).map_err(issue => CommandHost(issue)),
    )
    let original = @initial_arena.InstalledArenaPinnedLocalRead::new(host)
    self.host = Some(host)
    self.original_read_owner = Some(original)
    let resources = command_preparation_value(
      original
      .acquire_read(
        read_budget,
        {
          bytes: read_domain_bytes,
          limits: profile.read_domain_limits,
          execution_ceiling: self.native_storage.read_facility_ceiling,
        },
        if remote_budget is None {
          Some({
            bytes: profile.sqlite_domain_bytes,
            limits: profile.sqlite_domain_limits,
            execution_ceiling: self.native_storage.sqlite_domain_facility_ceiling,
          })
        } else {
          None
        },
        observe_domains=(host, scope) => {
          let before = self.observe_extent_work(host, scope)
          () => {
            record_command_extent_work(
              before,
              self.observe_extent_work(host, scope),
              49,
            )
          }
        },
      )
      .map_err(command_original_read_issue),
    )
    self.read = Some(resources.read)
    self.read_domain = Some(resources.read_domain)
    self.sqlite_domain = resources.journal_domain
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
fn command_original_read_issue(
  issue : @initial_arena.InstalledArenaPinnedLocalReadIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    Bootstrap(issue) => CommandHost(issue)
    Domain(issue) => CommandDomain(issue)
    Read(issue) => CommandRead(issue)
    Resources(issue) => CommandPair(issue)
  }
}

///|
// The same already acquired Read admits the full original Runtime. Its
// allocations remain in that same domain when the one consumer pair is bound;
// no second backing, Host, Read claim, or refill is constructed here.
fn LocalCommandPreparationOriginal::acquire_runtime(
  self : LocalCommandPreparationOriginal,
  root : String,
  source : String,
  platform : String,
  manifest_digest : String,
) -> Result[Unit, LocalCommandPreparationIssue] {
  native_timing_begin(10)
  defer native_timing_end(10)
  if self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    self.runtime is Some(_) ||
    self.pair is Some(_) ||
    source != self.profile.source ||
    self.native_storage.source != source {
    return Err(CommandUnavailable)
  }
  guard self.host is Some(host) &&
    self.original_read_owner is Some(original) &&
    self.read is Some(read) &&
    self.sqlite_domain is Some(sqlite_domain) else {
    return Err(CommandUnavailable)
  }
  let profile = self.profile
  try {
    let runtime = match
      @local_host.open_native_local_packaged_runtime_in_original_read(
        Some((host, read)),
        root,
        source,
        platform,
        manifest_digest,
        profile.diagnostic_ceiling,
        command_preparation=true,
      ) {
      Ok(value) => value
      Err(Pending(value, issue)) => {
        self.runtime = Some(value)
        return Err(CommandRuntime(issue))
      }
      Err(Refused(issue)) => return Err(CommandRuntime(issue))
    }
    self.runtime = Some(runtime)
    let (sqlite_path, crypto_path) = command_preparation_value(
      runtime.library_paths().map_err(issue => CommandRuntime(issue)),
    )
    let (sqlite_member, crypto_member) = command_preparation_value(
      runtime.command_library_members().map_err(issue => CommandRuntime(issue)),
    )
    self.crypto_path = crypto_path
    self.crypto_member = Some(crypto_member)
    let acquired = command_preparation_value(
      host
      .prepare_sqlite_library(
        sqlite_domain,
        sqlite_path,
        profile.sqlite_heap_bytes,
        profile.diagnostic_ceiling,
        command_member=Some(sqlite_member),
      )
      .map_err(issue => CommandSqlite(issue)),
    )
    let sqlite = match acquired {
      ReadySqlite(value) => value
      PendingSqlite(value, issue) => {
        self.sqlite = Some(value)
        return Err(CommandSqlite(issue))
      }
    }
    self.sqlite = Some(sqlite)
    let pair = command_preparation_value(
      original.bind_native_sqlite(sqlite).map_err(issue => CommandPair(issue)),
    )
    self.pair = Some(pair)
    // H remains the physical maximum, independent of this first finite
    // consuming block. Later constructors acquire backing before Read resize.
    let consumer_execution = Int64::min(
      profile.consumer_execution_bytes,
      command_preparation_option(self.initial_read_budget()).read_execution,
    )
    let consumer = command_preparation_value(
      host
      .prepare_local_host_read_consumer(
        pair,
        profile.consumer_retained_bytes,
        consumer_execution,
      )
      .map_err(issue => CommandPair(issue)),
    )
    self._retained_consumer = Some(consumer)
    // This fixed registration belongs to the selected outer control lifetime,
    // before any entry of the one consuming phase. It is not another Read quote.
    self.component = Some(
      command_preparation_value(
        host
        .prepare_local_host_read_crypto_control(pair, read)
        .map_err(issue => CommandReadCrypto(issue)),
      ),
    )
    command_preparation_value(
      runtime
      .bind_original_host_resources(pair)
      .map_err(issue => CommandRuntime(issue)),
    )
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => Err(issue)
  }
}

///|
fn LocalCommandPreparationOriginal::enter(
  self : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.closing || self.closed || self.primary is Some(_) || self.phase_open {
    return Err(CommandUnavailable)
  }
  guard self.host is Some(host) && self.pair is Some(pair) else {
    return Err(CommandUnavailable)
  }
  guard self.runtime is Some(_) else { return Err(CommandUnavailable) }
  // Both closed callers follow trusted internal acquisition/projection work.
  // Exchanging this same Read phase changes no package fact; protected Runtime
  // observation and actual pair/Library lifetime remain with their owners.
  match host.enter_local_host_phase(pair, @initial_arena.HostRead) {
    Err(issue) => Err(CommandPair(issue))
    Ok(_) => {
      self.phase_open = true
      Ok(())
    }
  }
}

///|
fn LocalCommandPreparationOriginal::leave(
  self : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if !self.phase_open {
    return Ok(())
  }
  guard self.host is Some(host) && self.pair is Some(pair) else {
    return Err(CommandUnavailable)
  }
  match host.leave_local_host_phase(pair) {
    Err(issue) => Err(CommandPair(issue))
    Ok(_) => {
      self.phase_open = false
      Ok(())
    }
  }
}

///|
// Only inside this original Read phase. The real typed component enforces
// constructor thread/current context and keeps every partial Library receiver.
fn LocalCommandPreparationOriginal::library(
  self : LocalCommandPreparationOriginal,
  inner : Bool,
) -> Result[@local_crypto.Library, LocalCommandPreparationIssue] {
  if (!self.phase_open && !self.journal_read_open) ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) {
    return Err(CommandUnavailable)
  }
  let retained = if inner { self.inner_library } else { self.outer_library }
  if retained is Some(library) {
    return Ok(library)
  }
  guard self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.read is Some(read) &&
    self.runtime is Some(_) else {
    return Err(CommandUnavailable)
  }
  try {
    if self.outer_library is None && self.inner_library is None {
      // Read only the already captured path. Runtime current owns its own phase
      // and must have been checked before entry; nested Runtime calls refuse.
      let path = self.crypto_path
      guard self.crypto_member is Some(crypto_member) else {
        return Err(CommandUnavailable)
      }
      let acquired = command_preparation_value(
        host
        .prepare_local_host_read_crypto(
          pair,
          read,
          path,
          self.profile.crypto_heap_bytes,
          self.profile.diagnostic_ceiling,
          command_member=Some(crypto_member),
        )
        .map_err(issue => CommandReadCrypto(issue)),
      )
      match acquired {
        ReadyCrypto(value) => self.component = Some(value)
        PendingCrypto(value, issue) => {
          self.component = Some(value)
          self.retain_primary(CommandComponent(issue))
          return Err(CommandComponent(issue))
        }
      }
    }
    let component = command_preparation_value(
      host
      .current_crypto_component(self.component.unwrap())
      .map_err(issue => CommandComponent(issue)),
    )
    let acquired = command_preparation_value(
      component.new_library().map_err(issue => CommandSignature(issue)),
    )
    let (library, issue) = match acquired {
      ReadyCryptoLibrary(value) => (value, None)
      PendingCryptoLibrary(value, issue) =>
        (value, Some(CommandSignature(issue)))
    }
    if inner {
      self.inner_library = Some(library)
    } else {
      self.outer_library = Some(library)
    }
    match issue {
      None => Ok(library)
      Some(issue) => {
        self.retain_primary(issue)
        Err(issue)
      }
    }
  } catch {
    LocalCommandPreparationStop(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// The same Reader keeps its partial Root/failure. A returned String is still a
// managed material alias and must retire before this command's Read can close.
fn LocalCommandPreparationOriginal::text_file(
  self : LocalCommandPreparationOriginal,
  root : String,
  name : String,
  maximum : Int64,
  ordinary_name~ : Bool = false,
) -> Result[String, LocalCommandPreparationIssue] {
  if (!self.phase_open && !self.journal_read_open) ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) {
    return Err(CommandUnavailable)
  }
  let result = if ordinary_name {
    @files.read_bounded_ordinary_text_file_in_current_read_context_with_custody(
      root,
      name,
      maximum,
      self.profile.diagnostic_ceiling,
    )
  } else {
    @files.read_bounded_text_file_in_current_read_context_with_custody(
      root,
      name,
      maximum,
      self.profile.diagnostic_ceiling,
    )
  }
  match result {
    Ok(text) => Ok(text)
    Err(failure) => {
      self.read_failure = Some(failure)
      let issue = CommandFilesystem(failure.issue())
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// Drop no original on cleanup failure. Runtime and Journal each own their own
// full scope brackets; Library/Reader aliases are released only inside the
// same original Read cleanup. A closed carrier is not a final physical ACK.
fn LocalCommandPreparationOriginal::close_checked(
  self : LocalCommandPreparationOriginal,
  observe_published_stop~ : ((LocalStoppedRunReply) -> Unit)? = None,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.closed {
    return Ok(())
  }
  self.closing = true
  try {
    self.cleanup_stage = "leave-command-read"
    command_preparation_value(self.leave())
    if self.remote_http is Some(remote) {
      self.cleanup_stage = "remote-http"
      command_preparation_value(remote.close(self))
    }
    if self.standalone_cleanup_open {
      guard self.host is Some(host) && self.read is Some(read) else {
        return Err(CommandUnavailable)
      }
      command_preparation_value(
        host
        .leave_domain_original_read(read)
        .map_err(issue => CommandRead(issue)),
      )
      self.standalone_cleanup_open = false
    }
    if self.journal_read_open {
      return Err(CommandUnavailable)
    }
    if self.journal is Some(journal) && journal.original_host() is None {
      // Inactive routing metadata can exist before the first Journal open.
      // A failed open may retain its own Read/SQL return; finish that original
      // flight before closing metadata allocated outside the entered domains.
      command_preparation_value(
        journal
        .finish_pending_original_scope()
        .map_err(issue => CommandAdoption(issue)),
      )
    }
    command_preparation_value(self.close_run_work(observe_published_stop~))
    |> ignore
    if self.journal is Some(journal) {
      command_preparation_value(
        journal
        .finish_pending_original_scope()
        .map_err(issue => CommandAdoption(issue)),
      )
    }
    if self.host is Some(host) {
      command_preparation_value(self.finish_business_backing_scope(host))
    }
    self.cleanup_stage = "business-execution"
    command_preparation_value(self.close_business_execution())
    if !self.http_sources.returned() {
      self.cleanup_stage = "source-http-originals"
      command_preparation_value(
        self.with_host_read_cleanup(() => {
          if self.http_sources.close() {
            Ok(())
          } else {
            Err(CommandRemoteHttpCleanup)
          }
        }),
      )
    }
    command_preparation_value(
      @local_host.close_original_local_host(
        () => (self.retained_product, self.adoption),
        () => self.runtime,
        self.original_read_owner,
        issue => {
          match issue {
            Runtime(cause) => {
              self.cleanup_stage = "runtime"
              CommandRuntime(cause)
            }
            Crypto(cause) => CommandSignature(cause)
            Read(cause) => {
              self.cleanup_stage = "host-read"
              command_original_read_issue(cause)
            }
            ReadDomains(cause) => {
              self.cleanup_stage = "host-domains"
              command_original_read_issue(cause)
            }
            UnopenedAdoption(cause) => {
              self.cleanup_stage = "adoption"
              CommandCapture(cause)
            }
            Installation(cause) => {
              self.cleanup_stage = "journal"
              match cause {
                AdoptionOriginal(issue) => CommandAdoption(issue)
                AdoptionJournal(issue) => CommandJournal(issue)
                _ => CommandCapture(cause)
              }
            }
          }
        },
        with_read_cleanup=close => self.with_host_read_cleanup(close),
        return_read_children=() => self.return_host_read_children(),
        after_installation=() => self.retained_product = None,
        after_read=() => {
          self.pair = None
          self._retained_consumer = None
          self.read = None
          self.sqlite = None
        },
      ),
    )
    self.original_read_owner = None
    self.read_domain = None
    self.sqlite_domain = None
    self.host = None
    self.closed = true
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => Err(issue)
  }
}

///|
fn LocalCommandPreparationOriginal::close_run_work(
  self : Self,
  observe_published_stop~ : ((LocalStoppedRunReply) -> Unit)? = None,
) -> Result[
  @local_host.NativeClientSavedRunState?,
  LocalCommandPreparationIssue,
] {
  // A pending Saved publication still borrows its original review/current
  // scope. Settle its actual payload children before cutting those aliases.
  self.cleanup_stage = "run-observation"
  self
  .close_run_observation()
  .bind(_ => {
    self.cleanup_stage = "business-children"
    self.close_business_children(
      observe_published_stop.map(observe => {
        run => {
          match run {
            RetainedRun(id, state) =>
              observe({
                delivery_run_id: state.original_manifest().map(_ => id),
                wire: state.state_wire(),
              })
            WaitingRun(wire) => observe({ delivery_run_id: None, wire, })
            ReturnedUnpublished(saved) =>
              observe({
                delivery_run_id: None,
                wire: local_saved_run_reply(saved),
              })
          }
        }
      }),
    )
  })
  .bind(_ => {
    self.cleanup_stage = "business-operation"
    self.close_business_operation(operation => {
      operation.close_captured_journal_database()
    })
  })
  .bind(_ => self.finish_registered_effect_stop())
  .map(stopped => {
    if stopped is Some(state) && observe_published_stop is Some(observe) {
      observe({ delivery_run_id: None, wire: state.wire(), })
    }
    stopped
  })
}

///|
fn LocalCommandPreparationOriginal::finish_registered_effect_stop(
  self : Self,
) -> Result[
  @local_host.NativeClientSavedRunState?,
  LocalCommandPreparationIssue,
] {
  guard self.registered_effect_stop is Some((answer, selected)) else {
    return Ok(None)
  }
  guard self.journal is Some(journal) else {
    return Err(CommandRunObservationPending)
  }
  // Return the transport in the still-live Read. Entering final Host
  // cleanup would retire the pair needed to observe the original Run.
  self.cleanup_stage = "registered-effect-transport"
  if !self.http_sources.returned() {
    match journal.with_original_read(_ => self.http_sources.close()) {
      Err(issue) => return Err(CommandAdoption(issue))
      Ok(false) => return Err(CommandRemoteHttpCleanup)
      Ok(true) => ()
    }
  }
  self.cleanup_stage = "registered-effect-stop"
  answer
  .observe_returned_registered_effect_stop(
    journal,
    selected,
    @local_host.AdoptedLocalCheckpointAnswer,
  )
  .map_err(issue => CommandAdoption(issue))
  .map(stopped => {
    self.registered_effect_stop = None
    stopped
  })
}

///|
fn LocalCommandPreparationOriginal::with_host_read_cleanup(
  self : Self,
  close : () -> Result[Unit, LocalCommandPreparationIssue],
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.host is Some(host) && self.read is Some(read) else {
    return Err(CommandUnavailable)
  }
  self
  .begin_host_read_cleanup(host, read)
  .bind(_ => {
    let result = close()
    let returned = self.leave_host_read_cleanup(host, read)
    result.bind(_ => returned)
  })
}

///|
fn LocalCommandPreparationOriginal::begin_host_read_cleanup(
  self : Self,
  host : @initial_arena.InstalledArenaHost,
  read : @initial_arena.InstalledArenaOriginalRead,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.pair is Some(pair) {
    host
    .enter_local_host_cleanup(pair, @initial_arena.HostRead)
    .map_err(issue => CommandPair(issue))
    .map(_ => self.phase_open = true)
  } else if !self.standalone_cleanup_open {
    host
    .enter_domain_original_read_cleanup(read)
    .map_err(issue => CommandRead(issue))
    .map(_ => self.standalone_cleanup_open = true)
  } else {
    Ok(())
  }
}

///|
fn LocalCommandPreparationOriginal::leave_host_read_cleanup(
  self : Self,
  host : @initial_arena.InstalledArenaHost,
  read : @initial_arena.InstalledArenaOriginalRead,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.pair is Some(_) {
    self.leave()
  } else {
    host
    .leave_domain_original_read(read)
    .map_err(issue => CommandRead(issue))
    .map(_ => self.standalone_cleanup_open = false)
  }
}

///|
fn LocalCommandPreparationOriginal::return_host_read_children(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  try {
    if self.host is Some(host) {
      if self.read is Some(read) && self.remote_http is None {
        command_preparation_value(self.begin_host_read_cleanup(host, read))
        self.cleanup_stage = "publication-entrance"
        command_preparation_value(self.close_publication_entrance())
        if self.read_failure is Some(failure) {
          command_preparation_value(
            failure
            .retry_cleanup()
            .map_err(issue => CommandFilesystemCleanup(issue)),
          )
          self.read_failure = None
        }
        if self.operator_host is Some(original) {
          self.cleanup_stage = "operator-host"
          command_preparation_value(
            original.close().map_err(issue => CommandAdoption(issue)),
          )
          self.operator_host = None
          self.operator_host_wire = None
        }
        if self.product_parent_failure is Some(failure) {
          self.cleanup_stage = "product-parent-partial"
          command_preparation_value(
            failure
            .retry_cleanup()
            .map_err(issue => CommandFilesystemCleanup(issue)),
          )
          self.product_parent_failure = None
        }
        if self.product_parent is Some(parent) {
          self.cleanup_stage = "product-parent"
          command_preparation_value(
            parent.close().map_err(issue => CommandFilesystemCleanup(issue)),
          )
          self.product_parent = None
        }
        if self.product is Some(product) {
          self.cleanup_stage = "product"
          command_preparation_value(
            product.close().map_err(issue => CommandAdoption(issue)),
          )
        }
        if self.selected_root_failure is Some(failure) {
          self.cleanup_stage = "configuration-root-partial"
          command_preparation_value(
            failure
            .retry_cleanup()
            .map_err(issue => CommandFilesystemCleanup(issue)),
          )
          self.selected_root_failure = None
        }
        if self.selected_root is Some(root) {
          self.cleanup_stage = "configuration-root"
          command_preparation_value(
            root.close().map_err(issue => CommandFilesystemCleanup(issue)),
          )
          self.selected_root = None
        }
        if self.inner_library is Some(library) {
          self.cleanup_stage = "inner-library"
          command_preparation_value(
            library.close_checked().map_err(issue => CommandSignature(issue)),
          )
          self.inner_library = None
        }
        if self.outer_library is Some(library) {
          self.cleanup_stage = "outer-library"
          command_preparation_value(
            library.close_checked().map_err(issue => CommandSignature(issue)),
          )
          self.outer_library = None
        }
        self.cleanup_stage = "project-originals"
        self.file.retire_declarations()
        if self.project is Some(project) &&
          project.mock_declarations is Some(original) {
          match original.retire_originals() {
            Ok(true) => ()
            Ok(false) => return Err(CommandUnavailable)
            Err(issue) => return Err(CommandProjectMock(issue))
          }
        }
        self.project = None
        // These closed records still retain Read-managed aliases. Keep them
        // through their real close and then retire our own last references.
        // The closed Journal and Adoption still retain their actual SQLite DB.
        // Its final alias must retire in the same original SQLite frame below,
        // after these Read-side descriptor/Library acknowledgements.
        self.product = None
        self.reply_outcome = None
        self.runtime = None
        self.crypto_path = ""
        self.crypto_member = None
        if self.component is Some(component) {
          self.cleanup_stage = "crypto-component"
          guard self.pair is Some(pair) else { return Err(CommandUnavailable) }
          // This caller already owns the exact original cleanup frame. Do not
          // reenter the domain through the legacy owning close operation.
          command_preparation_value(
            host
            .close_local_host_read_crypto_component(pair, read, component)
            .map_err(issue => CommandReadCrypto(issue)),
          )
          self.component = None
        }
        command_preparation_value(self.leave_host_read_cleanup(host, read))
      }
      if self.pair is Some(pair) {
        if self.journal is Some(_) || self.adoption is Some(_) {
          self.cleanup_stage = "closed-journal-aliases"
          command_preparation_value(
            host
            .enter_local_host_cleanup(pair, @initial_arena.HostSqlite)
            .map_err(issue => CommandPair(issue)),
          )
          self.phase_open = true
          // Physical DB/Session/Root close already acknowledged above. This
          // retires only our original managed aliases, while the DB finalizer
          // can observe its actual SQLite context. It is not a close receipt.
          self.journal = None
          self.adoption = None
          command_preparation_value(self.leave())
        }
      } else if self.sqlite is Some(sqlite) {
        command_preparation_value(
          host
          .close_sqlite_library(sqlite)
          .map_err(issue => CommandSqlite(issue)),
        )
        self.sqlite = None
      }
    }
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => Err(issue)
  }
}

///|
fn LocalCommandPreparationOriginal::command_journal(
  self : Self,
) -> @local_host.NativeLocalJournalCapture? {
  if self.closing ||
    self.closed ||
    self.phase_open ||
    self.journal_read_open ||
    self.primary is Some(_) ||
    self.reply_outcome is Some(_) {
    return None
  }
  self.journal
}

///|
fn[T] LocalCommandPreparationOriginal::with_command_journal_read(
  self : Self,
  journal : @local_host.NativeLocalJournalCapture,
  operation : (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> T,
  resume_result~ : @local_host.NativeLocalReadPolicyBinding? = None,
) -> Result[T, @local_host.NativeLocalAdoptionIssue] {
  let entered = host => {
    self.journal_read_open = true
    let value = operation(host, journal)
    self.finish_command_journal_read_frame()
    value
  }
  journal.with_original_read(entered, resume_result~)
}

///|
fn LocalCommandPreparationOriginal::finish_command_journal_read_frame(
  self : Self,
) -> Unit {
  // The normal observer requires a live joined pair, not its later stopped
  // cleanup route. Use this existing returned Read frame without reentry.
  if self.host is Some(physical) &&
    self.read_domain is Some(domain) &&
    !self.read_inventory_recorded {
    self.read_inventory_recorded = self.record_domain_inventory(
      physical, domain, 4,
    )
  }
  self.journal_read_open = false
}

///|
// Publish the caller's original outcome before the Native Owner attempts its
// scope leave. A failed exchange keeps both that outcome and the original.
fn LocalCommandPreparationOriginal::read_command(
  self : LocalCommandPreparationOriginal,
  operation : (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> Result[String, String],
) -> Result[String, LocalCommandPreparationIssue] {
  native_timing_begin(27)
  defer native_timing_end(27)
  guard self.command_journal() is Some(journal) else {
    return Err(CommandUnavailable)
  }
  let executed = self.with_command_journal_read(journal, (host, capture) => {
    let outcome = operation(host, capture)
    self.reply_outcome = Some(
      match outcome {
        Ok(body) =>
          match self.recover_command_observations(capture) {
            Ok(_) => Ok(body)
            Err(message) => Err(message)
          }
        Err(_) => outcome
      },
    )
  })
  match executed {
    Err(issue) => {
      let primary = match journal.original_failure() {
        Some(original) =>
          CommandJournal(@local_host.JournalAdoption(original.issue()))
        None => CommandAdoption(issue)
      }
      self.retain_primary(primary)
      Err(command_preparation_read_return_issue(self.reply_outcome, primary))
    }
    Ok(_) =>
      match self.reply_outcome {
        Some(Ok(body)) => Ok(body)
        Some(Err(message)) => {
          // A retained application message must not keep this Read alive
          // after its reply alias retires. The original/copy overlap belongs
          // to the declared caller-control inventory, not Host.control_bytes.
          let primary_message = command_control_copy_text(message)
          self.retain_primary(CommandApplication(primary_message))
          Err(CommandApplication(primary_message))
        }
        None => Err(CommandUnavailable)
      }
  }
}

///|
// Business and final Store cleanup cannot enter a new normal Read.
// Reconcile private Result owners before returning this original Read.
fn LocalCommandPreparationOriginal::recover_command_observations(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> Result[Unit, String] {
  guard self.run_observation is Some(observation) &&
    observation.store is Some(store) &&
    observation.selected_namespace is Some(namespace_id) else {
    return Ok(())
  }
  match
    store.recover_private_results_in_original_read(
      @local_host.journal_run_decode_working,
    ) {
    Ok(_) => {
      observation.private_results_recovered = true
      capture.recover_unselected_expired_reviews_in_original_read(
        store,
        namespace_id,
        @env.now().reinterpret_as_int64(),
      )
      Ok(())
    }
    Err(issue) => {
      self.retain_primary(CommandRunObservationStore(issue))
      Err("LocalPrivateResultRecoveryUnavailable")
    }
  }
}

///|
// The callback outcome remains borrowed from this retained command until main
// reports it, before child cleanup. A failed physical return cannot replace an
// application failure with a generic supplier diagnostic, or publish a reply.
// The original return issue remains on the capture and primary cleanup record.
fn command_preparation_read_return_issue(
  outcome : Result[String, String]?,
  return_issue : LocalCommandPreparationIssue,
) -> LocalCommandPreparationIssue {
  match outcome {
    Some(Err(message)) => CommandApplication(message)
    None | Some(Ok(_)) => return_issue
  }
}

///|
fn LocalCommandPreparationOriginal::stage_installation(
  self : LocalCommandPreparationOriginal,
  location : LocalProductLocation,
  originals : Array[(String, Bytes)],
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.phase_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.product is None else {
    return Err(CommandUnavailable)
  }
  try {
    let product = command_preparation_value(
      @local_host.prepare_native_local_product_configuration_capture_in_current_read_context(
        location.parent_path,
        location.directory_name,
        self.profile.diagnostic_ceiling,
      ).map_err(issue => CommandAdoption(issue)),
    )
    self.product = Some(product)
    command_preparation_value(
      product
      .stage_installation_configuration(originals)
      .map_err(issue => CommandAdoption(issue)),
    )
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// The explicit initializer observes only the original Product parent. This
// discovery capability is retained independently of the Product constructor's
// own Roots/Lock, and closes before that original Lock may acknowledge release.
fn LocalCommandPreparationOriginal::select_product_parent(
  self : LocalCommandPreparationOriginal,
  path : String,
) -> Result[@local_filesystem.Root, LocalCommandPreparationIssue] {
  if !self.phase_open ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    self.product_parent is Some(_) ||
    self.product_parent_failure is Some(_) {
    return Err(CommandUnavailable)
  }
  match
    @local_filesystem.open_root_in_current_read_context_with_custody(
      path,
      self.profile.diagnostic_ceiling,
    ) {
    Ok(parent) => {
      self.product_parent = Some(parent)
      Ok(parent)
    }
    Err(failure) => {
      self.product_parent_failure = Some(failure)
      let issue = CommandFilesystemCleanup(failure.issue())
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// Retain this independently opened discovery Root before inspecting ownership.
// A matching path, decoded configuration or another Root cannot close it.
fn LocalCommandPreparationOriginal::select_configuration_root(
  self : LocalCommandPreparationOriginal,
  path : String,
) -> Result[@local_filesystem.Root, LocalCommandPreparationIssue] {
  if !self.phase_open ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    self.selected_root is Some(_) ||
    self.selected_root_failure is Some(_) {
    return Err(CommandUnavailable)
  }
  match
    @local_filesystem.open_root_in_current_read_context_with_custody(
      path,
      self.profile.diagnostic_ceiling,
      private_root=true,
    ) {
    Ok(root) => {
      self.selected_root = Some(root)
      Ok(root)
    }
    Err(failure) => {
      self.selected_root_failure = Some(failure)
      let issue = CommandFilesystemCleanup(failure.issue())
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// The same original holder is published before acquiring Roots, Lock or key
// material. Only explicit initialization selects the original initial branch;
// existing-only commands never manufacture absent installation originals.
fn LocalCommandPreparationOriginal::prepare_adoption(
  self : LocalCommandPreparationOriginal,
  input : @local_host.NativeLocalExistingAdoptionInput,
  initialize : Bool,
  explicit_adopt~ : Bool = false,
  model_configurations~ : Array[
    @local_host.NativeLocalModelConfigurationSelection,
  ]? = None,
  effect_http~ : Array[@local_host.NativeLocalHttpEffectFiles]? = None,
  model_authorization~ : @local_host.NativeLocalModelAuthorizationOriginal? = None,
  retained_sdk_read~ : Bool = false,
  source_originals~ : @local_host.NativeLocalInstalledSources? = None,
  environment_file~ : String? = None,
  selected_calendar~ : Bool = false,
  initialization~ : @local_host.NativeLocalJournalInitialization,
) -> Result[
  @local_host.NativeLocalAdoptionSession,
  LocalCommandPreparationIssue,
] {
  native_timing_begin(14)
  defer native_timing_end(14)
  if !self.phase_open ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    self.adoption is Some(_) ||
    self.native_storage.journal_shared_wal_bytes <= 0L {
    return Err(CommandUnavailable)
  }
  try {
    let crypto = command_preparation_value(self.library(true))
    let construction = Some(value => self.prepare_account_construction(value))
    let selected = if initialize && self.retained_product is None {
      @local_host.prepare_native_local_initial_adoption_capture_in_current_read_context(
        input,
        crypto,
        self.profile.diagnostic_ceiling,
        model_configurations~,
        effect_http~,
        model_authorization~,
        source_originals~,
        environment_file~,
        construction~,
      )
    } else {
      @local_host.prepare_native_local_existing_adoption_capture_in_current_read_context(
        input,
        crypto,
        self.profile.diagnostic_ceiling,
        model_configurations~,
        effect_http~,
        model_authorization~,
        source_originals~,
        environment_file~,
        construction~,
      )
    }
    let capture = command_preparation_value(
      selected.map_err(issue => CommandAdoption(issue)),
    )
    self.adoption = Some(capture)
    let operator_host = match self.operator_host {
      Some(original) =>
        Some(
          command_preparation_value(
            original.open().map_err(issue => CommandAdoption(issue)),
          ),
        )
      None => None
    }
    if capture
      .open(
        product=self.product,
        operator_host~,
        construction~,
        canonical_journal=true,
        journal_open=Some(@local_journal.open_host_journal),
        journal_adoption_open=if explicit_adopt {
          Some(@local_journal.reopen_host_journal_for_adoption)
        } else {
          None
        },
        retained_sdk_read~,
        read_effective_account=@effective_account.read_native_effective_account,
        retained_product=self.retained_product,
        selected_calendar~,
        initialization~,
      )
      .issue()
      is Some(issue) {
      self.retain_primary(CommandCapture(issue))
      return Err(self.primary.unwrap_or(CommandCapture(issue)))
    }
    match capture.original_session() {
      Some(session) => Ok(session)
      None => Err(CommandUnavailable)
    }
  } catch {
    LocalCommandPreparationStop(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
// Prepare the same Journal before its first Read/SQL exchange. Material is
// generated only by the same explicitly eligible original Session, never by
// restoring a path or reissuing a key after failure/Unknown.
fn LocalCommandPreparationOriginal::prepare_adopted_journal(
  self : LocalCommandPreparationOriginal,
  options : LocalInitialSigningAdoptionOptions,
  signing_installations~ : Array[
    @local_host.NativeLocalSigningInstallationSelection,
  ] = [],
) -> Result[Unit, LocalCommandPreparationIssue] {
  if !self.phase_open ||
    self.closing ||
    self.closed ||
    self.primary is Some(_) ||
    self.journal is Some(_) {
    return Err(CommandUnavailable)
  }
  // Match the real parsed settings to the pre-acquisition original envelope,
  // before signing material, inspection, DB open or any Journal mutation.
  if !self.native_storage.covers_journal(
      self.profile.source,
      options.max_records,
      options.max_snapshot_bytes,
    ) {
    return Err(CommandNativeStorage(NativeStorageInsufficient))
  }
  guard self.adoption is Some(adoption) &&
    self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.read is Some(read) else {
    return Err(CommandUnavailable)
  }
  try {
    let journal = if options.initialize_signing {
      let session = adoption.original_session().unwrap()
      let crypto = command_preparation_value(self.library(true))
      let material = command_preparation_value(
        session
        .create_initial_signing_material(
          crypto,
          host_signing_subject=options.initial_host_signing,
        )
        .map_err(original => CommandAdoption(original.issue())),
      )
      command_preparation_value(
        adoption
        .capture_initial_command_journal_with_original_resources(
          host,
          pair,
          read,
          material,
          @run_host.client_local_default_signing_bootstrap_policy(),
          options.ttl_ms,
          options.max_records,
          options.max_snapshot_bytes,
          metadata_retained=self.metadata_retained,
          signing_installations~,
        )
        .map_err(issue => CommandCapture(issue)),
      )
    } else {
      command_preparation_value(
        adoption
        .capture_command_journal_with_original_resources(
          host,
          pair,
          read,
          options.ttl_ms,
          options.max_records,
          options.max_snapshot_bytes,
          metadata_retained=self.metadata_retained,
          signing_installations~,
        )
        .map_err(issue => CommandCapture(issue)),
      )
    }
    self.journal = Some(journal)
    command_preparation_value(self.leave())
    // Routing preparation performs no activation, Store IO or Host admission.
    // Keep it outside the Read; read_command opens and enters the original
    // Journal in one closed call without a second configuration observation.
    if self.business is Some(business) &&
      business.profile.kind == SavedResultRead {
      command_preparation_value(self.prepare_business_operation())
    }
    Ok(())
  } catch {
    LocalCommandPreparationStop(issue) => {
      self.retain_primary(issue)
      Err(issue)
    }
  }
}

///|
fn LocalCommandPreparationOriginal::initial_read_budget(
  self : LocalCommandPreparationOriginal,
) -> @initial_arena.InstalledArenaOriginalReadBudget? {
  local_command_initial_read_budget(self.profile)
}

///|
fn[T] command_preparation_option(
  value : T?,
) -> T raise LocalCommandPreparationStop {
  match value {
    Some(value) => value
    None => raise LocalCommandPreparationStop(CommandInvalidProfile)
  }
}

///|
// The same selected initial Read basis is reused by its original command and
// Native component consumers. This projection issues no platform original.
fn local_command_initial_read_budget(
  profile : LocalCommandPreparationProfile,
) -> @initial_arena.InstalledArenaOriginalReadBudget? {
  let budget = profile.read_budget
  guard local_command_query_assets_capacity(profile.diagnostic_ceiling)
    is Some((assets_r, assets_e)) &&
    @execution.checked_preparation_add_product(
      assets_r,
      @local_host.native_relation_file_entry_raw_quote_control_bytes(),
      1L,
    )
    is Some(assets_r) &&
    @execution.checked_preparation_add_product(
      assets_e,
      @local_host.native_relation_file_entry_raw_quote_control_bytes(),
      1L,
    )
    is Some(assets_e) &&
    @execution.checked_preparation_add_product(
      budget.read_retained,
      assets_r,
      1L,
    )
    is Some(read_retained) &&
    @execution.checked_preparation_add_product(
      Int64::min(
        budget.read_execution,
        Int64::max(budget.bootstrap_execution, budget.workspace_execution),
      ),
      assets_e,
      1L,
    )
    is Some(read_execution) &&
    native_storage_sum([budget.bootstrap_retained, read_retained])
    is Ok(retained) &&
    native_storage_sum([
      budget.bootstrap_execution,
      budget.workspace_execution,
      read_execution,
    ])
    is Ok(execution) &&
    retained <= profile.read_domain_limits.retained_bytes &&
    execution <= profile.read_domain_limits.execution_bytes else {
    return None
  }
  // Compose after the old startup clipping. Query construction cannot vanish
  // behind min/max, consume presumed free bootstrap space or raise a ceiling.
  Some({ ..budget, read_retained, read_execution, })
}
