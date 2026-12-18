///|
// Actual original Session, Journal and Account diagnostics with explicitly
// selected legacy libraries; not an operational Read/SQL or business supplier.
#cfg(target="native")
fn submit_scope_current_capture(
  name : String,
  account : Bytes,
) -> NativeLocalJournalCapture raise {
  guard @authorization.admit_account_configuration_json(@utf8.decode(account))
    is Ok(_) else {
    fail("Scope fixture requires an admitted original Account before any I/O")
  }
  let base = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(base).unwrap()
  parent.create_directory(name).unwrap() |> ignore
  parent.close().unwrap()
  let path = base + "/" + name
  let source = @filesystem.open_private_root(path).unwrap()
  let writer = source.create_writer("account.stage", 4096L).unwrap()
  writer.append(account).unwrap()
  writer.seal("account.json").unwrap() |> ignore
  source.close().unwrap()
  let crypto = epoch_test_crypto()
  let session = begin_native_local_host_adoption(
    path, "host", path, "account.json", "operator", crypto,
  ).unwrap()
  // Capture is existing-only. Initialize this fresh fixture through the actual
  // Journal Owner, close it, then restore its original durable installation.
  let seeded = session
    .open_journal(local_journal_test_library(), crypto, 100.0, 8, 8388608L)
    .unwrap()
  seeded.close_owned_root_descriptors().unwrap()
  let existing = begin_existing_native_local_host_adoption_with_custody(
    path, "host", path, "account.json", "operator", crypto,
  ).unwrap()
  prepare_native_local_journal_capture(
    existing,
    local_journal_test_library(),
    crypto,
    100.0,
    8,
    8388608L,
  )
}

///|
#cfg(target="native")
test "Native submit scope identity stays exact without becoming Account permission" {
  let capture = submit_scope_current_capture(
    "submit-scope-current", policy_reuse_account_original,
  )
  assert_eq(capture.open().issue_family(), 0)
  let host = capture.original_host().unwrap()
  let material = host.adopted_current_material().unwrap()
  let scope = @host.client_local_adopted_authority_scope_cid(
    material,
    host.database,
    "operator",
    "cli",
  ).unwrap()
  assert_eq(
    scope,
    host.authority_scope_cid("operator", "cli", capture.crypto).unwrap(),
  )
  // This legacy component fixture cannot supply an installed physical Read.
  assert_true(
    capture.original_submit_allowed(host, material, "operator", "cli", scope)
    is Err(OriginalResourceScopePending),
  )
  let (request, _, _, _) = journal_test_run(
    "scope-current",
    "scope-run",
    scope~,
  )
  let authority = native_local_policy_authority_for(
    host,
    capture.crypto,
    "operator",
    "cli",
    request,
    SubmitOriginals,
  ).unwrap()
  assert_true(
    authority.current_with_material_for(host.journal, request, material),
  )
  let (changed_scope, _, _, _) = journal_test_run(
    "scope-changed",
    "scope-changed-run",
    scope="sha256:" + "0".repeat(64),
  )
  assert_false(
    authority.current_with_material_for(host.journal, changed_scope, material),
  )
  assert_true(
    native_local_policy_authority_for(
      host,
      capture.crypto,
      "operator",
      "cli",
      changed_scope,
      SubmitOriginals,
    )
    is Err(AuthorizationDenied),
  )
  let other_scope = @host.client_local_adopted_authority_scope_cid(
    material,
    host.database,
    "operator",
    "other",
  ).unwrap()
  let (other_request, _, _, _) = journal_test_run(
    "scope-other",
    "scope-other-run",
    scope=other_scope,
  )
  assert_true(
    native_local_policy_authority_for(
      host,
      capture.crypto,
      "operator",
      "other",
      other_request,
      SubmitOriginals,
    )
    is Err(AuthorizationDenied),
  )
  assert_false(
    native_local_policy_account_allowed(
      material,
      host.database,
      "operator",
      "other",
      SubmitOriginals,
    ),
  )
  let foreign = submit_scope_current_capture(
    "submit-scope-foreign", policy_reuse_account_original,
  )
  assert_eq(foreign.open().issue_family(), 0)
  let foreign_host = foreign.original_host().unwrap()
  let foreign_material = foreign_host.adopted_current_material().unwrap()
  assert_false(
    authority.current_with_material_for(host.journal, request, foreign_material),
  )
  assert_true(
    @host.client_local_adopted_authority_scope_cid(
      foreign_material,
      host.database,
      "operator",
      "cli",
    ).map_err(local_current_material_issue)
    is Err(CustodyLost),
  )
  assert_eq(foreign.close().issue_family(), 0)
  assert_eq(capture.close().issue_family(), 0)
  assert_false(
    authority.current_with_material_for(host.journal, request, material),
  )
  assert_true(
    @host.client_local_adopted_authority_scope_cid(
      material,
      host.database,
      "operator",
      "cli",
    ).map_err(local_current_material_issue)
    is Err(Closed),
  )
}

///|
#cfg(target="native")
test "Native submit scope DATA never overrides Deny or changed original custody" {
  let conflicting : Bytes = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[{\"entry_id\":\"allow\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"submit\"]},\"exclusions\":[]},{\"entry_id\":\"deny\",\"outcome\":\"deny\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"submit\"]},\"exclusions\":[]}]}"
  assert_true(
    @authorization.admit_account_configuration_json(@utf8.decode(conflicting))
    is Err(@authorization.ConflictingOutcomes(_)),
  )
  let denied : Bytes = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[{\"entry_id\":\"deny\",\"outcome\":\"deny\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"submit\"]},\"exclusions\":[]}]}"
  let capture = submit_scope_current_capture("submit-scope-denied", denied)
  assert_eq(capture.open().issue_family(), 0)
  let host = capture.original_host().unwrap()
  let material = host.adopted_current_material().unwrap()
  let scope = @host.client_local_adopted_authority_scope_cid(
    material,
    host.database,
    "operator",
    "cli",
  ).unwrap()
  assert_eq(
    scope,
    host.authority_scope_cid("operator", "cli", capture.crypto).unwrap(),
  )
  assert_true(
    capture.original_submit_allowed(host, material, "operator", "cli", scope)
    is Err(OriginalResourceScopePending),
  )
  let (request, _, _, _) = journal_test_run(
    "scope-denied",
    "scope-denied-run",
    scope~,
  )
  assert_true(
    native_local_policy_authority_for(
      host,
      capture.crypto,
      "operator",
      "cli",
      request,
      SubmitOriginals,
    )
    is Err(AuthorizationDenied),
  )
  assert_false(
    native_local_policy_account_allowed(
      material,
      host.database,
      "operator",
      "cli",
      SubmitOriginals,
    ),
  )
  let source = host.session.source_root
  source
  .reclaim_generation(host.session.source_name, host.session.source_generation)
  .unwrap()
  let replacement = source.create_writer("replacement.stage", 4096L).unwrap()
  replacement.append(denied).unwrap()
  replacement.seal(host.session.source_name).unwrap() |> ignore
  assert_true(
    @host.client_local_adopted_authority_scope_cid(
      material,
      host.database,
      "operator",
      "cli",
    ).map_err(local_current_material_issue)
    is Err(SourceChanged),
  )
  assert_true(
    host.authority_scope_cid("operator", "cli", capture.crypto)
    is Err(SourceChanged),
  )
  assert_eq(capture.close().issue_family(), 0)
}

///|
#cfg(target="js")
fn fixed_submit_account_journal(
  body : Bytes,
) -> (NativeLocalJournalCapture, () -> Unit) {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  local_adoption_write(root, "account.json", body).unwrap() |> ignore
  root.close().unwrap()
  open_fixed_account_test_journal(
    path,
    "account.json",
    epoch_test_crypto(),
    root_opening,
  )
}

///|
#cfg(target="js")
test "installed submission requires the current Account even with the exact original scope" {
  let wrong_scope = "sha256:" + "0".repeat(64)
  let reference = {
    let (allowed, release_allowed) = fixed_submit_account_journal(
      policy_reuse_account_original,
    )
    defer release_allowed()
    let (scope, reference, wrong_epoch) = allowed
      .with_original_read(_ => {
        let scope = allowed
          .authority_scope_cid_in_original_read("operator", "cli")
          .unwrap()
        let wrong_epoch = allowed.issue_epoch_in_original_read(
          "operator", "cli", wrong_scope, 1000.0,
        )
        let epoch = allowed
          .issue_epoch_in_original_read("operator", "cli", scope, 1000.0)
          .unwrap()
        let reference = prepare_native_client_submission_reference(
          epoch, "current-submit",
        ).unwrap()
        let intent = submitted_test_intent("SELECT 1 AS answer")
        allowed
        .record_submitted_intent_in_original_read(
          "operator", "cli", scope, reference, intent, 1001.0,
        )
        .unwrap()
        |> ignore
        (scope, reference, wrong_epoch)
      })
      .unwrap()
    assert_true(wrong_epoch is Err(Epoch(ScopeMismatch)))
    let (foreign, correct) = allowed
      .with_original_read(_ => {
        (
          allowed.lookup_submitted_intent_in_original_read(
            "operator", "cli", wrong_scope, reference, 1002.0,
          ),
          allowed.lookup_submitted_intent_in_original_read(
            "operator", "cli", scope, reference, 1002.0,
          ),
        )
      })
      .unwrap()
    assert_true(foreign is Err(Epoch(ScopeMismatch)))
    assert_true(
      correct is Ok(Submitted(record)) &&
      record.reference.wire == reference.wire,
    )
    let host = allowed.original_host().unwrap()
    let source = host.session.source_root
    let name = host.session.source_name
    // Allocate the replacement while the original inode is still live.
    let replacement = source
      .create_writer(
        name + ".stage",
        policy_reuse_account_original.length().to_int64(),
      )
      .unwrap()
    replacement.append(policy_reuse_account_original).unwrap()
    source.reclaim_generation(name, host.session.source_generation).unwrap()
    let generation = replacement.seal(name).unwrap()
    assert_false(generation == host.session.source_generation)
    let after_replacement = allowed.with_original_read(_ => {
      allowed.lookup_submitted_intent_in_original_read(
        "operator", "cli", scope, reference, 1003.0,
      )
    })
    assert_true(after_replacement is Err(SourceChanged))
    reference
  }
  let without_submit = @utf8.decode(policy_reuse_account_original).replace(
    old="\"operation\":{\"any_of\":[\"read\",\"submit\"]}",
    new="\"operation\":{\"any_of\":[\"read\"]}",
  )
  let (denied, release_denied) = fixed_submit_account_journal(
    @utf8.encode(without_submit),
  )
  defer release_denied()
  let (run_read, epoch, lookup) = denied
    .with_original_read(_ => {
      let scope = denied
        .authority_scope_cid_in_original_read("operator", "cli")
        .unwrap()
      (
        denied.authorize_in_original_read({
          principal: "operator",
          connection: "cli",
          resource: "run",
          operation: "read",
        }),
        denied.issue_epoch_in_original_read("operator", "cli", scope, 1000.0),
        denied.lookup_submitted_intent_in_original_read(
          "operator", "cli", scope, reference, 1002.0,
        ),
      )
    })
    .unwrap()
  assert_true(run_read is Ok(Allow(_)))
  assert_true(epoch is Err(Epoch(AuthorizationDenied)))
  assert_true(lookup is Err(Journal(AuthorizationDenied)))
}
