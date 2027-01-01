///|
fn local_publisher_test_account(publish : Bool) -> Bytes {
  let entries : Array[String] = []
  if publish {
    entries.push(
      (
        #|{"entry_id":"publish","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["publish"]},"exclusions":[]}
      ),
    )
  }
  // Account uses UTF-16 lexical order, not String's shortlex Compare. These
  // two fixed IDs are explicitly publish, submit; permissions are unchanged.
  entries.push(
    (
      #|{"entry_id":"submit","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["submit"]},"exclusions":[]}
    ),
  )
  @utf8.encode(
    "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[" +
    entries.join(",") +
    "]}",
  )
}

///|
// Physical Native definitions only until a separately selected execution lane.
// Only a fixture-owned Store custody binding is installed; no Result is committed.
#cfg(target="native")
fn local_publisher_fixture(
  name : String,
  publish : Bool,
) -> (
  NativeLocalHostConnection,
  @host.ClientRequestIdentity,
  @publication.PublicationContract,
  @publication_store.Store,
) {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_private_root(path).unwrap()
  let writer = root.create_writer(name + ".account.stage", 4096L).unwrap()
  writer.append(local_publisher_test_account(publish)).unwrap()
  writer.seal(name + ".account.json").unwrap() |> ignore
  let writer = root.create_writer(name + ".run.stage", 4096L).unwrap()
  writer
  .append(
    @utf8.encode(
      "{\"version\":\"actql-config/0.1\",\"native\":{\"run\":{\"namespace_id\":\"local\",\"store_authority_cid\":\"sha256:" +
      "b".repeat(64) +
      "\"}}}",
    ),
  )
  .unwrap()
  writer.seal(name + ".run.json").unwrap() |> ignore
  let crypto = epoch_test_crypto()
  let host = begin_native_local_host_adoption(
      path,
      name + ".host",
      path,
      name + ".account.json",
      "operator",
      crypto,
      configuration_files=[name + ".run.json"],
    )
    .unwrap()
    .open_journal(local_journal_test_library(), crypto, 100.0, 8, 8388608L)
    .unwrap()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    name,
    name + "-run",
    scope~,
  )
  host.journal
  .bind_run(
    request,
    prepared,
    compiled,
    definition,
    host.authorize({
      principal: "operator",
      connection: "cli",
      resource: "run",
      operation: "submit",
    })
    is Ok(Allow(_)),
  )
  .unwrap()
  |> ignore
  root.create_directory(name + ".store").unwrap() |> ignore
  let store = @publication_store.open_store(
    local_journal_test_library(),
    path + "/" + name + ".store",
    "sha256:" + "b".repeat(64),
    256L,
    8L,
    65536L,
  ).unwrap()
  let publication = install_native_client_cancellation_publication(
    store, "local", 65536, 8192, 64,
  ).unwrap()
  host.journal
  .bind_installed_publication(request, publication, () => {
    host.authorize({
      principal: "operator",
      connection: "cli",
      resource: "run",
      operation: "submit",
    })
    is Ok(Allow(_))
  })
  .unwrap()
  (host, request, definition, store)
}

///|
#cfg(target="native")
fn local_publisher_context(
  binding : NativeLocalPublisherBinding,
) -> @publication.PublicationRequestContext {
  let result = @publication.result_definition_contract(
    @publication.prepare_result_definition(
      @host.client_request_program_cid(binding.request),
      "answer",
    ).unwrap(),
  )
  let request = @publication.issue_publication_request(
    binding.definition,
    [result],
    "local",
    binding.authority.scope,
    binding.publication_policy_cid(),
    "sha256:" + "b".repeat(64),
    "2026-10-12T00:00:00.000Z",
    65536,
    8192,
    64,
  ).unwrap()
  @publication.project_publication_request_context(request).unwrap()
}

///|
#cfg(target="native")
fn local_publisher_facts(
  context : @publication.PublicationRequestContext,
) -> @native_publication.NativeRunPublicationAuthorization {
  {
    stage: "request",
    namespace_id: context.namespace_id,
    authority_scope_cid: context.authority_scope_cid,
    run_definition_cid: context.run_definition_cid,
    publication_request_cid: context.publication_request_cid,
    public_index_entry_cid: None,
  }
}

///|
#cfg(target="native")
test "Native Local publisher rejects submit-only Account without publication" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-submit-only", false,
  )
  assert_true(
    host.bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-submit-only.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    is Err(Journal(AuthorizationDenied)),
  )
  let submit = native_local_policy_authority_for(
    host,
    epoch_test_crypto(),
    "operator",
    "cli",
    request,
    SubmitOriginals,
  ).unwrap()
  let returned = host
    .select_original_run_publisher(
      { ..submit, purpose: RetainReturnedWork(AdoptedRunReader), },
      request,
      definition,
      "publisher-submit-only.run.json",
      store,
      None,
      None,
      None,
    )
    .unwrap()
  let record = host.journal.retained(request).unwrap().unwrap()
  returned.require_original_publisher_run(record).unwrap()
  assert_true(
    returned.require_original_publisher_run({
      ..record,
      publication_binding: Some("foreign-store"),
    })
    is Err(SelectionMismatch),
  )
  let context = local_publisher_context(returned)
  assert_false(returned.current())
  assert_false(
    returned.authorize_request(context, local_publisher_facts(context)),
  )
  assert_true(
    host.prepare_publication_observation_authority(returned)
    is Err(ForeignOriginal),
  )
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
#cfg(target="native")
test "Native Local publisher binds original Account selected Store and Run without revision changes" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-originals", true,
  )
  let binding = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-originals.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let before = host.journal.lookup(request, binding.current()).unwrap()
  let context = local_publisher_context(binding)
  let facts = local_publisher_facts(context)
  assert_true(binding.authorize_request(context, facts))
  assert_eq(binding.account_body, host.session.source_body)
  assert_eq(
    binding.publication_policy_cid(),
    host.configuration().unwrap().configuration_cid(),
  )
  for
    changed in [
      { ..context, namespace_id: "foreign", },
      { ..context, authority_scope_cid: "sha256:" + "f".repeat(64), },
      { ..context, run_definition_cid: "sha256:" + "f".repeat(64), },
      { ..context, publication_policy_cid: "sha256:" + "f".repeat(64), },
      { ..context, publication_target_cid: "sha256:" + "f".repeat(64), },
    ] {
    assert_false(
      binding.authorize_request(changed, local_publisher_facts(changed)),
    )
  }
  assert_false(
    binding.authorize_request(context, {
      ..facts,
      publication_request_cid: "sha256:" + "f".repeat(64),
    }),
  )
  let after = host.journal.lookup(request, binding.current()).unwrap()
  guard before is Retained(before) && after is Retained(after) else {
    abort("expected retained original")
  }
  assert_eq(before.revision, after.revision)
  host.close().unwrap()
  assert_true(store.close().unwrap())
  assert_false(binding.current())
  assert_false(binding.authorize_request(context, facts))
}

///|
#cfg(target="native")
test "Native Local publisher refuses foreign caller missing selection and foreign Run" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-foreign", true,
  )
  assert_true(
    host.bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "other",
      "cli",
      request,
      definition,
      "publisher-foreign.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    is Err(Journal(AuthorizationDenied)),
  )
  assert_true(
    host.bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "unselected.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    is Err(SelectionMismatch),
  )
  let (_, _, _, foreign) = journal_test_run("foreign", "foreign-run")
  assert_true(
    host.bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      foreign,
      "publisher-foreign.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    is Err(SelectionMismatch),
  )
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
#cfg(target="native")
test "Native Local publisher keeps lost configuration custody unavailable instead of repairing" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-lost-custody", true,
  )
  let binding = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-lost-custody.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let context = local_publisher_context(binding)
  let facts = local_publisher_facts(context)
  assert_true(binding.authorize_request(context, facts))
  let table = @utf8.encode("client_local_adoption")
  let key = @utf8.encode("adoption")
  assert_true(
    submitted_test_remove_record(
      host.database,
      table,
      table.length(),
      key,
      key.length(),
    ),
  )
  assert_false(binding.current())
  assert_false(binding.authorize_request(context, facts))
  assert_true(
    host.database.read("client_local_adoption", "adoption")
    is Err(@sqlite.NotFound),
  )
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
#cfg(target="native")
test "Native Local publisher rejects a foreign Store even with the same authority CID" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-store", true,
  )
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_private_root(path).unwrap()
  root.create_directory("publisher-other-store").unwrap() |> ignore
  let foreign = @publication_store.open_store(
    local_journal_test_library(),
    path + "/publisher-other-store",
    "sha256:" + "b".repeat(64),
    256L,
    8L,
    65536L,
  ).unwrap()
  assert_true(
    host.bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-store.run.json",
      foreign,
      operations=standalone_journal_access(host.database),
    )
    is Err(SelectionMismatch),
  )
  assert_true(foreign.close().unwrap())
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
test "Native terminal Content policy preimages preserve the installed Run and scope" {
  let store = "sha256:" + "1".repeat(64)
  let definition = "sha256:" + "2".repeat(64)
  let scope = "sha256:" + "3".repeat(64)
  // Independent canonical UTF-8 JSON and SHA-256 from Node crypto.
  let (availability, issuer) = @host.local_captured_content_storage_policy(
    store, scope, definition, "2099-01-01T00:00:00.000Z",
  )
  assert_eq(
    availability, "sha256:f01ab9aadaa638064b58191284e4c96b7deb60bccc81fbfdf90b94cf2d01ce5c",
  )
  assert_eq(
    issuer, "sha256:368ebff49261645efea7cf79ae9320e1f2a0c9f7ce497d8abde3317644b3ae88",
  )
}

///|
#cfg(target="js")
fn open_node_publisher_test_store(
  host : NativeLocalHostConnection,
  authority : String,
  capacity_bytes~ : Int64 = 4096L,
) -> @publication_store.Store {
  let parent = host.session.parent
  let name = @host.client_local_publication_results_directory()
  let owner = match parent.inspect_directory(name).unwrap() {
    Some(owner) => owner
    None => parent.create_directory(name).unwrap()
  }
  let selection = @publication_store.CombinedJournal(
    (host.database, host.session.root, host.ownership, host.publication_clocks),
  )
  @publication_store.open_original_local_store_with_custody(
    selection,
    None,
    host.session.parent_path + "/" + name,
    authority,
    capacity_bytes,
    8L,
    65536L,
    root_ownership=Some(owner),
    root_primitives=@node_filesystem.node_local_filesystem(),
  ).unwrap()
}

///|
#cfg(target="js")
test "Node Run keeps its selected publication Journal when another Store has the same authority" {
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  let (host, release_host) = open_publisher_test_account(
    "publisher-node-store-original", true, crypto,
  )
  defer release_host()
  let (other, release_other) = open_publisher_test_account(
    "publisher-node-store-foreign", true, crypto,
  )
  defer release_other()
  let store_authority = "sha256:" + "b".repeat(64)
  let store = open_node_publisher_test_store(host, store_authority)
  let foreign = open_node_publisher_test_store(other, store_authority)
  let original_custody = store.custody_location().unwrap()
  let foreign_custody = foreign.custody_location().unwrap()
  assert_eq(original_custody.0, store_authority)
  assert_eq(foreign_custody.0, store_authority)
  assert_not_eq(original_custody, foreign_custody)
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "publication-journal-node",
    "original-run",
    scope~,
  )
  let authority = native_local_policy_authority_for(
    host,
    crypto,
    "operator",
    "cli",
    request,
    SubmitOriginals,
  ).unwrap()
  let current = () => authority.current_for(host.journal, request)
  let journal = host.journal
  journal.bind_run(request, prepared, compiled, definition, current()).unwrap()
  |> ignore
  let install = (candidate : @publication_store.Store) => {
    install_native_client_cancellation_publication(
      candidate, "local", 65536, 8192, 64,
    ).unwrap()
  }
  let original = install(store)
  let key = @host.client_request_scope_cid(request)
  let before = host.database.read("client_runs", key).unwrap()
  let checks = Ref(0)
  assert_true(
    journal.bind_installed_publication(request, original, () => {
      checks.val += 1
      checks.val == 1 && current()
    })
    is Err(AuthorizationDenied),
  )
  assert_eq(checks.val, 2)
  let refused = host.database.read("client_runs", key).unwrap()
  assert_eq((refused.revision, refused.body), (before.revision, before.body))
  journal.bind_installed_publication(request, original, current).unwrap()
  let saved = host.database.read("client_runs", key).unwrap()
  assert_eq(saved.revision, before.revision + 1L)
  assert_eq(
    journal.retained(request).unwrap().unwrap().publication_binding,
    original.binding,
  )
  journal.bind_installed_publication(request, original, current).unwrap()
  assert_true(
    journal.bind_installed_publication(request, install(foreign), current)
    is Err(ChangedIntent),
  )
  let after = host.database.read("client_runs", key).unwrap()
  assert_eq(after.body, saved.body)
  assert_eq(after.revision, saved.revision)
  assert_true(foreign.close(recover_private_results=false).unwrap())
  assert_true(store.close(recover_private_results=false).unwrap())
  other.close().unwrap()
  host.close().unwrap()
}
