///|
// The observer wraps the real Host's current port; no fake adoption, Account,
// Store or retained Run can make material current. Names identify fresh roots.
#cfg(target="native")
test "Publisher predicate material preserves each scope and Account current fence" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-material-fences", true,
  )
  let publisher = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-material-fences.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let calls = Ref(0)
  let material = @host.bind_client_local_adopted_host_material(host.database, () => {
    calls.val += 1
    host.current_adoption_material()
  }).unwrap()
  assert_eq(calls.val, 1)
  for index in 0..<3 {
    assert_true(
      publisher.authority.current_with_material_for(
        host.journal,
        request,
        material,
      ),
    )
    assert_eq(calls.val, 1 + (index + 1) * 2)
  }
  // Each predicate enters the original current port for scope and Account.
  // Their callback-free pure computations do not require duplicate checks.
  assert_eq(calls.val, 7)
  assert_true(publisher.current())
  host.close().unwrap()
  assert_false(
    publisher.authority.current_with_material_for(
      host.journal,
      request,
      material,
    ),
  )
  assert_eq(calls.val, 8)
  assert_false(publisher.current())
  assert_true(store.close().unwrap())
}

///|
#cfg(target="native")
test "Publisher shared material refuses original custody lost in final Account callback" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-material-lost", true,
  )
  let publisher = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-material-lost.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let calls = Ref(0)
  let removed = Ref(false)
  let material = @host.bind_client_local_adopted_host_material(host.database, () => {
    calls.val += 1
    if calls.val == 3 {
      let table = @utf8.encode("client_local_adoption")
      let key = @utf8.encode("adoption")
      removed.val = submitted_test_remove_record(
        host.database,
        table,
        table.length(),
        key,
        key.length(),
      )
    }
    host.current_adoption_material()
  }).unwrap()
  assert_false(
    publisher.authority.current_with_material_for(
      host.journal,
      request,
      material,
    ),
  )
  assert_eq(calls.val, 3)
  assert_true(removed.val)
  assert_false(publisher.current())
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
#cfg(target="native")
test "Publisher shared material cannot use another Host or foreign request scope" {
  let original = policy_reuse_host_fixture("publisher-material-original")
  let other = policy_reuse_host_fixture("publisher-material-foreign")
  let crypto = epoch_test_crypto()
  let scope = original.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (request, _, _, _) = journal_test_run("material", "material-run", scope~)
  let authority = native_local_policy_authority_for(
    original,
    crypto,
    "operator",
    "cli",
    request,
    ReadResultPolicy("answer"),
  ).unwrap()
  let calls = Ref(0)
  let foreign = @host.bind_client_local_adopted_host_material(other.database, () => {
    calls.val += 1
    other.current_adoption_material()
  }).unwrap()
  assert_eq(calls.val, 1)
  assert_false(
    authority.current_with_material_for(original.journal, request, foreign),
  )
  assert_false(
    authority.current_with_material_for(other.journal, request, foreign),
  )
  let (foreign_request, _, _, _) = journal_test_run(
    "foreign-material", "foreign-material-run",
  )
  assert_false(
    authority.current_with_material_for(
      original.journal,
      foreign_request,
      foreign,
    ),
  )
  assert_eq(calls.val, 1)
  original.close().unwrap()
  other.close().unwrap()
}

///|
// Keep the original positive fixture's actual failure as a typed refusal. This
// literal is independent of the corrected helper and never becomes an Allow.
test "Publisher fixture preserves original noncanonical Account entry rejection" {
  let original = "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[{\"entry_id\":\"submit\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"submit\"]},\"exclusions\":[]},{\"entry_id\":\"publish\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"publish\"]},\"exclusions\":[]}]}"
  assert_eq(
    @authorization.admit_account_configuration_json(original).map(_ => ()),
    Err(@authorization.NonCanonicalOrder("$.entries[1].entry_id")),
  )
}

///|
#cfg(target="js")
fn open_publisher_test_account(
  name : String,
  publish : Bool,
  crypto : @crypto.Library,
) -> (NativeLocalHostConnection, () -> Unit) {
  let (path, root_opening, custody) = local_source_authority_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let account = name + ".account.json"
  let writer = root.create_writer(name + ".stage", 4096L).unwrap()
  writer.append(local_publisher_test_account(publish)).unwrap()
  writer.seal(account).unwrap() |> ignore
  root.close().unwrap()
  open_local_source_authority_test_journal(
    path, name, account, crypto, root_opening,
  )
}

///|
#cfg(target="js")
test "Node publisher authority keeps the adopted Account and current Journal scope" {
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  let (original, release_original) = open_publisher_test_account(
    "publisher-node-original", true, crypto,
  )
  defer release_original()
  let (submit_only, release_submit_only) = open_publisher_test_account(
    "publisher-node-submit-only", false, crypto,
  )
  defer release_submit_only()
  let request_for = (host : NativeLocalHostConnection) => {
    let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
    let (request, _, _, _) = journal_test_run("publisher-node", "run", scope~)
    request
  }
  let submit_only_request = request_for(submit_only)
  assert_true(
    native_local_policy_authority_for(
      submit_only,
      crypto,
      "operator",
      "cli",
      submit_only_request,
      SubmitOriginals,
    )
    is Ok(_),
  )
  assert_true(
    native_local_policy_authority_for(
      submit_only,
      crypto,
      "operator",
      "cli",
      submit_only_request,
      PublishRun,
    )
    is Err(AuthorizationDenied),
  )

  let request = request_for(original)
  let authority = native_local_policy_authority_for(
    original,
    crypto,
    "operator",
    "cli",
    request,
    PublishRun,
  ).unwrap()
  assert_true(authority.current_for(original.journal, request))
  assert_false(authority.current_for(submit_only.journal, request))
  assert_false(authority.current_for(original.journal, submit_only_request))
  let calls = Ref(0)
  let foreign = submit_only
    .bind_current_adoption_material(() => {
      calls.val += 1
      submit_only.current_adoption_material()
    })
    .unwrap()
  assert_false(
    authority.current_with_material_for(original.journal, request, foreign),
  )
  assert_eq(calls.val, 1)
  submit_only.close().unwrap()

  let adoption = original.database
    .read("client_local_adoption", "adoption")
    .unwrap()
  calls.val = 0
  let current = original
    .bind_current_adoption_material(() => {
      calls.val += 1
      if calls.val == 3 {
        original.database.begin_immediate().unwrap()
        original.database
        .remove_exact(
          "client_local_adoption",
          "adoption",
          adoption.revision,
          adoption.body,
        )
        .unwrap()
        original.database.commit().unwrap()
      }
      original.current_adoption_material()
    })
    .unwrap()
  assert_false(
    authority.current_with_material_for(original.journal, request, current),
  )
  assert_eq(calls.val, 3)
  assert_true(
    original.database.read("client_local_adoption", "adoption")
    is Err(@sqlite.NotFound),
  )
  assert_false(authority.current_for(original.journal, request))
  original.close().unwrap()
  assert_false(authority.current_for(original.journal, request))
}
