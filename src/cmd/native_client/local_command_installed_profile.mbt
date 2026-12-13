///|
// A closed installer candidate for static command preparation. These finite
// facilities are selected before their actual FD/mapping/context acquisitions;
// they do not estimate all-input demand or grant a business Run any capacity.
// Ordinary runtime values use the trusted platform allocator. Explicit native
// domains retain their own actual backing, currentness and cleanup duties.
fn local_command_installed_profile(
  source : String,
  manifest : String,
  shared_journal_wal~ : Bool = false,
  publication_snapshot_bytes~ : Int64? = None,
) -> LocalCommandPreparationProfile raise ClientStop {
  let mib = 1048576L
  let read_ceiling = 96L * mib
  let sqlite_total = 48L * mib
  let max_snapshot_bytes = 8L * mib
  let (_, shared_wal_bytes) = native_storage_wal_quote(
    shared_journal_wal, max_snapshot_bytes, publication_snapshot_bytes,
  ).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  // Partition the same SQLite ceiling between its domain and one WAL mapping.
  let sqlite_ceiling = sqlite_total - shared_wal_bytes
  let sqlite_heap = 32L * mib
  let read_budget : @initial_arena.InstalledArenaOriginalReadBudget = {
    bootstrap_retained: mib,
    bootstrap_execution: mib,
    workspace_execution: 8L * mib,
    read_retained: 7L * mib,
    read_execution: read_ceiling,
  }
  // Keep every existing read/workspace claim and facility ceiling. The
  // enclosing ledger sums those actual simultaneous claims, not unused
  // capacity from a larger allocation.
  let read_retained = native_storage_sum([
    read_budget.bootstrap_retained,
    read_budget.read_retained,
  ]).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  let read_execution = native_storage_sum([
    read_budget.bootstrap_execution,
    read_budget.workspace_execution,
    read_budget.read_execution,
  ]).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  // Initial Read working extents above are unchanged. Later original Result
  // constructors use the SAME ordinary finite policy, rather than treating
  // that small startup basis as a separate all-input ceiling. The original
  // window acquires only actual checked demand before allocation.
  let read_policy = @local_values.client_local_preparation_initial_limits(
    @local_values.client_local_resource_policy(),
  ).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  let declared_read_retained = Int64::max(
    read_retained,
    read_policy.retained_bytes,
  )
  let declared_read_execution = Int64::max(
    read_execution,
    read_policy.execution_bytes,
  )
  let read_payload = native_storage_sum([
    declared_read_retained, declared_read_execution,
  ]).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  // Use actual provider control/context geometry for each complete domain.
  // SQLite's existing occupied-page facility includes its contained heap;
  // adding that heap again would quote the same bytes twice.
  let read_domain = local_command_domain_bytes(read_payload).unwrap_or_else(() => {
    stop("LocalCommandPreparationLayoutUnavailable")
  })
  let sqlite_domain = local_command_domain_bytes(sqlite_ceiling).unwrap_or_else(() => {
      stop("LocalCommandPreparationLayoutUnavailable")
    },
  )
  let domains = native_storage_sum([read_domain, sqlite_domain]).unwrap_or_else(() => {
      stop("LocalCommandPreparationLayoutUnavailable")
    },
  )
  let (arena, control) = local_command_backing_layout(domains).unwrap_or_else(() => {
    stop("LocalCommandPreparationLayoutUnavailable")
  })
  let sqlite_minimum = @local_sqlite.command_domain_necessary_bytes(
    sqlite_domain, sqlite_heap,
  ).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  if sqlite_minimum <= 0L || sqlite_minimum > sqlite_ceiling {
    stop("LocalCommandPreparationLayoutUnavailable")
  }
  let host_execution = native_storage_sum([arena, shared_wal_bytes]).unwrap_or_else(() => {
      stop("LocalCommandPreparationLayoutUnavailable")
    },
  )
  let recipe = initial_crypto_hex_recipe(manifest) catch {
    ClientStop(_) => stop("PackagedLocalRuntimeInvalid")
  }
  {
    source,
    recipe,
    arena_bytes: arena,
    control_bytes: control,
    host_limits: {
      planning_work: 1024,
      // One shared-capacity attempt and one provisioning attempt for EACH
      // unchanged child attempt declaration. No child return refills them.
      attempts: 1 + 1 + 64 + 1 + 32,
      holdings: 64,
      transfer_bytes: 16L * mib,
      retained_bytes: 0L,
      execution_bytes: host_execution,
    },
    read_domain_bytes: read_domain,
    read_domain_limits: {
      planning_work: 512,
      attempts: 64,
      holdings: 32,
      transfer_bytes: 8L * mib,
      retained_bytes: declared_read_retained,
      execution_bytes: declared_read_execution,
    },
    sqlite_domain_bytes: sqlite_domain,
    sqlite_domain_limits: {
      planning_work: 256,
      attempts: 32,
      holdings: 16,
      transfer_bytes: 8L * mib,
      retained_bytes: 0L,
      execution_bytes: sqlite_ceiling,
    },
    read_budget,
    consumer_retained_bytes: mib,
    consumer_execution_bytes: read_ceiling,
    sqlite_heap_bytes: sqlite_heap,
    crypto_heap_bytes: 2L * mib,
    diagnostic_ceiling: 4096,
    native_storage: {
      source,
      max_snapshot_bytes,
      read_selection: CommandReadFiniteFacility(read_ceiling),
      platform_selection: CommandPlatformInitialOsFacility,
      sqlite_domain_selection: CommandSqliteDomainFiniteFacility(sqlite_ceiling),
      loader_platform_execution_bytes: None,
      sqlite_heap_selection: Some(SqliteFiniteFacility),
      sqlite_external_execution_bytes: None,
      shared_journal_wal,
      publication_snapshot_bytes,
      shared_control_bytes: Some(control),
    },
  }
}

///|
// Select static preparation, explicit adoption and the admitted public Run
// scope. This choice performs no IO and creates no physical original.
fn local_command_preparation_selected(
  matches : @argparse.Matches,
  retained_stream_selected~ : Bool = false,
) -> Bool raise ClientStop {
  if matches.subcommand is Some(("read", _)) {
    return retained_stream_selected && required(matches, "mode") == "local"
  }
  if !(matches.subcommand is Some(("check", _)) ||
    (
      matches.subcommand is Some((operation, child)) &&
      local_quick_query_requested(operation, child)
    ) ||
    matches.subcommand is Some(("explain", _)) ||
    matches.subcommand is Some(("run", _)) ||
    matches.subcommand
    is Some(
      (
        "connect"
        | "checkpoint-state"
        | "delivery-attempt"
        | "lookup-policy-upgrade",
        _,
      ),
    ) ||
    matches.subcommand is Some(("new-submission", _)) ||
    matches.subcommand is Some(("lookup-submission", _)) ||
    matches.subcommand is Some(("lookup-request", _)) ||
    (
      retained_stream_selected &&
      matches.subcommand
      is Some(
        (
          "lookup-preparation-grant"
          | "lookup-preparation-raw"
          | "upgrade-policy",
          _,
        ),
      )
    ) ||
    matches.subcommand is Some(("cancel", _)) ||
    matches.subcommand is Some(("lookup-cancellation", _)) ||
    local_checkpoint_action_selected(matches, "approve") ||
    local_checkpoint_action_selected(matches, "reject") ||
    matches.subcommand is Some(("reconcile", _)) ||
    (
      matches.subcommand is Some(("result", child)) &&
      optional(child, "run") is Some(_)
    ) ||
    local_command_status_selected(matches) ||
    matches.subcommand is Some(("adopt", _))) {
    return false
  }
  required(matches, "mode") == "local" ||
  local_project_default_local_candidate(matches)
}

///|
// Selection only. Result retains the bounded command Read/SQLite facilities;
// a new computation still selects its separate complete business candidate.
fn local_command_profile_selection(
  static_profile : LocalCommandPreparationProfile,
  matches : @argparse.Matches,
) -> (LocalCommandPreparationProfile, LocalCommandBusinessProfile?) raise ClientStop {
  if matches.subcommand is Some(("run", _)) ||
    matches.subcommand is Some(("check", _)) ||
    (
      matches.subcommand is Some(("explain", child)) &&
      optional(child, "run") is None
    ) ||
    (
      matches.subcommand is Some((operation, child)) &&
      local_quick_query_requested(operation, child)
    ) {
    let (profile, business) = local_command_source_free_business_profile(
      static_profile,
    )
    (profile, Some(business))
  } else if matches.subcommand is Some(("approve" | "reject" | "reconcile", _)) {
    let (profile, business) = local_command_backed_business_profile(
      static_profile,
      SavedEffectApply,
    )
    (profile, Some(business))
  } else if matches.subcommand is Some(("result", _)) ||
    (
      static_profile.native_storage.publication_snapshot_bytes is Some(_) &&
      matches.subcommand is Some(("read", _))
    ) {
    (static_profile, Some(local_command_saved_result_read_profile()))
  } else {
    (static_profile, None)
  }
}

///|
fn local_sdk_product_command_requested(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  guard matches.subcommand is Some((operation, child)) &&
    optional(matches, "config-file") is None &&
    optional(matches, "host-config") is None else {
    return false
  }
  match operation {
    "adopt" => !child.flags.get("initialize-signing").unwrap_or(false)
    "sql" | "run" | "status" => true
    "explain" => optional(child, "run") is Some(_)
    "aql" => local_quick_query_requested(operation, child)
    _ => false
  }
}

///|
// Reserve the joint storage profile before opening the consuming Host.
// The later Journal selection and actual result-directory FD bind the Store.
fn local_command_default_publication_snapshot(
  matches : @argparse.Matches,
) -> Int64? raise ClientStop {
  guard required(matches, "mode") == "local" ||
    local_project_default_local_candidate(matches) else {
    return None
  }
  Some(@run_host.client_local_product_sdk_settings().journal_snapshot_bytes)
}

///|
/// The optional receipt lives in the selected private configuration or
/// installation Owner, outside the fixed package inventory.
fn local_command_runtime_verification_root(
  matches : @argparse.Matches,
) -> String? raise ClientStop {
  if optional(matches, "config-file") is Some(_) {
    let root = required(matches, "config-root")
    return if local_product_path(root) { Some(root) } else { None }
  }
  if optional(matches, "state-dir") is Some(state) {
    return if local_product_path(state) { Some(state) } else { None }
  }
  if required(matches, "mode") == "local" &&
    !local_project_requires_read(matches) {
    return local_product_bounded_home().bind(home => {
      if local_product_path(home) {
        Some(home + "/.actql-local")
      } else {
        None
      }
    })
  }
  None
}

///|
// Successful parse precedes this call. The exact initial launcher context and
// compiled source are retained by the same early entry. Store the same carrier
// BEFORE its first backing/Host/Root/Reader acquisition, including failures.
fn prepare_native_command_invocation(
  matches : @argparse.Matches,
  publication_snapshot_bytes~ : Int64? = None,
) -> Unit raise ClientStop {
  native_timing_begin(8)
  defer native_timing_end(8)
  let retained_stream_selected = publication_snapshot_bytes is Some(_)
  if !local_command_preparation_selected(matches, retained_stream_selected~) {
    return
  }
  let explicit_operational = (
      matches.subcommand is Some(("run", _)) ||
      (retained_stream_selected && matches.subcommand is Some(("read", _))) ||
      (
        matches.subcommand is Some((operation, child)) &&
        local_quick_query_requested(operation, child)
      ) ||
      matches.subcommand is Some(("status", _)) ||
      matches.subcommand is Some(("reconcile", _)) ||
      matches.subcommand is Some(("new-submission", _)) ||
      matches.subcommand is Some(("lookup-submission", _)) ||
      matches.subcommand is Some(("lookup-request", _)) ||
      (
        retained_stream_selected &&
        matches.subcommand
        is Some(
          (
            "lookup-preparation-grant"
            | "lookup-preparation-raw"
            | "upgrade-policy",
            _,
          ),
        )
      ) ||
      matches.subcommand is Some(("cancel", _)) ||
      matches.subcommand is Some(("lookup-cancellation", _)) ||
      (
        matches.subcommand is Some(("explain", child)) &&
        optional(child, "run") is Some(_)
      ) ||
      matches.subcommand is Some(("result", _))
    ) &&
    matches.sources.get("config-file") is Some(@argparse.Argv)
  let context = match command_preargument_retained_context() {
    Ok(Some(value)) => value
    Ok(None) if explicit_operational =>
      stop("ExplicitLocalConfigurationRequiresOriginalSupplier")
    Ok(None) => stop("PackagedLocalRuntimeUnavailable")
    Err(_) => stop("LocalCommandPreparationUnavailable")
  }
  if command_preparation_invocation.val is Some(_) {
    stop("LocalCommandPreparationUnavailable")
  }
  if !(matches.sources.get("config-root") is Some(@argparse.Default)) &&
    !(matches.sources.get("config-file") is Some(@argparse.Argv)) {
    stop("ExplicitLocalRootRequiresConfiguration")
  }
  let (root, source, platform, manifest) = local_product_context(context)
  let actual_source = command_preparation_result(command_preargument_source())
  if source != actual_source || !command_compiled_platform_matches(platform) {
    stop("PackagedLocalRuntimeChanged")
  }
  let static_profile = local_command_installed_profile(
    actual_source,
    manifest,
    shared_journal_wal=true,
    publication_snapshot_bytes~,
  )
  let (profile, business) = local_command_profile_selection(
    static_profile, matches,
  )
  let original = command_preparation_result(
    prepare_local_command_preparation_original(profile, business~),
    stage=Some("prepare"),
  )
  command_preparation_invocation.val = Some(original)
  command_preparation_result(
    original.acquire(
      root,
      source,
      platform,
      manifest,
      verification_root=local_command_runtime_verification_root(matches) catch {
        _ => None
      },
    ),
    stage=Some("acquire"),
  )
  command_preparation_result(original.enter(), stage=Some("enter"))
}

///|
// Close the selected provider's outer-control layout around the complete
// simultaneous child domains. A larger business reservation changes this
// control requirement too; no fixed spare region or residual credit is used.
fn local_command_backing_layout(domains : Int64) -> (Int64, Int64)? {
  if domains <= 0L {
    return None
  }
  let mut bytes = match
    native_storage_page_round(domains, native_storage_page_bytes()) {
    Ok(value) => value
    Err(_) => return None
  }
  for _ in 0..<16 {
    guard @initial_bootstrap.command_backing_control_necessary_bytes(bytes)
      is Some(control) &&
      control > 0L &&
      control <= 9223372036854775807L - domains else {
      return None
    }
    let necessary = match
      native_storage_page_round(domains + control, native_storage_page_bytes()) {
      Ok(value) => value
      Err(_) => return None
    }
    if necessary <= bytes {
      return Some((bytes, control))
    }
    bytes = necessary
  }
  None
}
