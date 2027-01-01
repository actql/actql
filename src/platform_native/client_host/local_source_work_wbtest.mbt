///|
#cfg(target="native")
fn local_source_authority_test_roots() -> (
  String,
  NativeLocalAdoptionRootOpening,
  NativeLocalAdoptionOpenFailure?,
) {
  (
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
    LegacyPrivateRoots,
    None,
  )
}

///|
#cfg(target="js")
fn local_source_authority_test_roots() -> (
  String,
  NativeLocalAdoptionRootOpening,
  NativeLocalAdoptionOpenFailure?,
) {
  product_staging_test_roots()
}

///|
#cfg(target="native")
fn open_local_source_authority_test_journal(
  path : String,
  name : String,
  account : String,
  crypto : @crypto.Library,
  _root_opening : NativeLocalAdoptionRootOpening,
) -> (NativeLocalHostConnection, () -> Unit) {
  let host = begin_native_local_host_adoption(
      path,
      name + ".host",
      path,
      account,
      "operator",
      crypto,
    )
    .unwrap()
    .open_journal(local_journal_test_library(), crypto, 100.0, 8, 8388608L)
    .unwrap()
  (host, () => ())
}

///|
#cfg(target="js")
fn open_local_source_authority_test_journal(
  path : String,
  _name : String,
  account : String,
  crypto : @crypto.Library,
  root_opening : NativeLocalAdoptionRootOpening,
) -> (NativeLocalHostConnection, () -> Unit) {
  let (journal, release) = open_fixed_account_test_journal(
    path, account, crypto, root_opening,
  )
  (journal.original_host().unwrap(), release)
}

///|
#cfg(target="js")
fn open_fixed_test_read_resources(
  request_preparation? : @resources.LedgerLimits,
  read_retained_limit? : Int64,
) -> @arena.InstalledArenaPinnedLocalRead {
  let mib = 1048576L
  let limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let read_extent = 8L * mib
  let (read_budget, standard_read_limits) = @arena.installed_local_read_budget(
    limits, read_extent,
  )
  let read_limits = {
    ..standard_read_limits,
    retained_bytes: read_retained_limit.unwrap_or(
      standard_read_limits.retained_bytes,
    ),
  }
  let read_bytes = read_limits.retained_bytes + read_limits.execution_bytes
  let journal_bytes = @arena.installed_local_journal_capacity()
  let request_bytes = request_preparation
    .map(limits => limits.retained_bytes + limits.execution_bytes)
    .unwrap_or(0L)
  let host_bytes = read_bytes + journal_bytes + request_bytes
  let (host_limits, journal_limits) = @arena.installed_local_host_journal_limits(
    host_bytes,
    journal_bytes,
    request_preparation~,
  )
  @arena.open_installed_arena_pinned_local_read(
    "a".repeat(40),
    Bytes::make(32, 1),
    {
      host_bytes,
      host_limits,
      host_control_bytes: mib,
      journal_wal_bytes: 0L,
      read_bytes,
      read_limits,
      read_budget,
      journal_bytes,
      journal_limits,
      consumer_retained: mib,
      consumer_execution: read_extent,
    },
  ).unwrap()
}

///|
#cfg(target="js")
fn open_fixed_account_test_journal(
  path : String,
  account : String,
  crypto : @crypto.Library,
  root_opening : NativeLocalAdoptionRootOpening,
  request_preparation? : @resources.LedgerLimits,
  configuration_files~ : Array[String] = [],
  account_id~ : String = "operator",
  journal_open~ : NativeLocalJournalOpen = @local_journal.open_host_journal,
  signing_policy~ : @host.ClientLocalSigningBootstrapPolicy? = None,
) -> (NativeLocalJournalCapture, () -> Unit) {
  let scoped = open_fixed_test_read_resources(request_preparation?)
  let (arena_host, read, resources) = scoped.originals().unwrap()
  let adoption = prepare_local_existing_adoption_capture(
    {
      parent_path: path,
      state_name: @host.client_local_journal_state_directory(),
      source_path: path,
      source_name: account,
      account_id,
      configuration_files,
      managed_root_path: Some(
        path + "/" + @host.client_local_publication_results_directory(),
      ),
    },
    crypto,
    root_opening,
    existing_only=false,
  ).unwrap()
  guard adoption
    .open(canonical_journal=true, journal_open=Some(journal_open))
    .issue()
    is None else {
    abort("Source authority fixture could not adopt its Account")
  }
  let prepared = match signing_policy {
    None =>
      adoption.capture_journal_with_original_resources(
        arena_host, resources, read, 100.0, 8, 8388608L,
      )
    Some(policy) => {
      let session = adoption.journal_capture_session().unwrap()
      let keys = session.create_initial_signing_material(crypto).unwrap()
      adoption.capture_initial_journal_with_original_resources(
        arena_host, resources, read, keys, policy, 100.0, 8, 8388608L,
      )
    }
  }
  let journal = prepared.unwrap()
  guard journal.open().issue() is None else {
    abort("Source authority fixture could not open its fixed Journal")
  }
  (
    journal,
    () => {
      guard adoption.close().issue() is None else {
        abort("Source authority fixture could not release its Journal")
      }
      scoped.close().unwrap()
    },
  )
}

///|
fn local_source_authority_test_account(submit : Bool, read : Bool) -> Bytes {
  let entries : Array[String] = []
  // Account wire entries must ascend by entry_id: source-read before submit.
  if read {
    entries.push(
      (
        #|{"entry_id":"source-read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/main/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]}
      ),
    )
  }
  if submit {
    entries.push(
      (
        #|{"entry_id":"submit","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["submit"]},"exclusions":[]}
      ),
    )
  }
  @utf8.encode(
    "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[" +
    entries.join(",") +
    "]}",
  )
}

///|
fn local_source_authority_fixture(
  name : String,
  submit : Bool,
  read : Bool,
) -> (NativeLocalHostConnection, () -> Unit) {
  let (path, root_opening, custody) = local_source_authority_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let account = name + ".account.json"
  let writer = root.create_writer(name + ".stage", 4096L).unwrap()
  writer.append(local_source_authority_test_account(submit, read)).unwrap()
  writer.seal(account).unwrap() |> ignore
  root.close().unwrap()
  open_local_source_authority_test_journal(
    path,
    name,
    account,
    epoch_test_crypto(),
    root_opening,
  )
}

///|
#cfg(target="js")
fn remove_local_source_authority_test_adoption(
  host : NativeLocalHostConnection,
) -> Unit {
  let table = "client_local_adoption"
  let key = "adoption"
  host.journal
  .transaction(() => {
    host.database
    .read(table, key)
    .bind(row => host.database.remove_exact(table, key, row.revision, row.body))
    .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
  })
  .unwrap()
}
