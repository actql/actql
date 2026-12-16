///|
fn product_test_parent(name : String) -> String {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_private_root(path).unwrap()
  root.create_directory(name).unwrap() |> ignore
  path + "/" + name
}

///|
test "SDK Product staging writes the selected originals into source once" {
  let path = product_test_parent("product-sdk-source")
  let name = "install"
  let originals = @host.client_local_product_sdk_bootstrap_originals(
    path + "/" + name + "/source",
    "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let new_capture = () => {
    let prepared = prepare_native_local_product_configuration_capture_in_current_read_context(
      path, name, 128,
    ).unwrap()
    { ..prepared, root_opening: LegacyPrivateRoots, }
  }
  let capture = new_capture()
  let files = originals.source_files()
  capture.stage_installation_configuration(originals.source_files()).unwrap()
  assert_true(
    capture.stage_installation_configuration(files)
    is Err(OriginalResourceScopePending),
  )
  let root = capture.original.root.unwrap()
  let source = capture.original.source_root.unwrap()
  assert_eq(files.map(file => file.0), [
    "account.json", "compute.json", "environment.json", "result-policy.json", "retention-policy.json",
    "retention.json", "run-policy-profile.json", "sdk-read.json", "store.json",
  ])
  for (filename, body) in files {
    assert_eq(local_adoption_read(source, filename, 65536L).unwrap().0, body)
    assert_eq(root.inspect_generation(filename).unwrap(), None)
  }
  assert_true(root.inspect_directory("results").unwrap() is Some(_))
  assert_eq(root.inspect_directory("state").unwrap(), None)
  guard capture.opening is ProductStaged(staged) else {
    fail("the installed source proof was lost")
  }
  assert_eq(staged.files.map(file => file.0), files.map(file => file.0))
  let roles = @host.client_local_product_sdk_settings()
  let selected = select_native_local_configuration(
    source,
    roles.account,
    roles.file_names(),
    Some(path + "/" + name + "/results"),
    epoch_test_crypto(),
  ).unwrap()
  let (account_body, generation) = local_adoption_read(
    source,
    roles.account,
    65536L,
  ).unwrap()
  let root_identity = root.private_ownership().unwrap()
  let source_identity = source.private_ownership().unwrap()
  assert_true(
    staged.matches_selection(
      root,
      root_identity,
      source_identity,
      (roles.account, account_body, generation),
      selected,
    ),
  )
  let changed_account = Bytes::from_array(
    Array::makei(account_body.length(), index => {
      if index == 0 {
        (account_body[index].to_int() ^ 1).to_byte()
      } else {
        account_body[index]
      }
    }),
  )
  assert_false(
    staged.matches_selection(
      root,
      root_identity,
      source_identity,
      (roles.account, changed_account, generation),
      selected,
    ),
  )
  assert_false(
    staged.matches_selection(
      root,
      root_identity,
      source_identity,
      (
        roles.account,
        account_body,
        { ..generation, inode: generation.inode + 1UL, },
      ),
      selected,
    ),
  )
  let foreign_path = product_test_parent("product-sdk-other-installation")
  let foreign_root = @filesystem.open_private_root(foreign_path).unwrap()
  assert_false(
    staged.matches_selection(
      foreign_root,
      foreign_root.private_ownership().unwrap(),
      source_identity,
      (roles.account, account_body, generation),
      selected,
    ),
  )
  foreign_root.close().unwrap()
  selected.managed.unwrap().root.close().unwrap()
  let conflict = new_capture()
  assert_true(
    conflict.stage_installation_configuration(originals.source_files())
    is Err(Filesystem(@filesystem.Conflict)),
  )
  conflict.close().unwrap()
  for (filename, body) in files {
    assert_eq(local_adoption_read(source, filename, 65536L).unwrap().0, body)
  }
  capture.close().unwrap()
  assert_true(capture.descriptor_cleanup_acknowledged())
}

///|
test "standard File bootstrap still requires the original first installation" {
  let standard = @authorization.local_standard_profile_identity()
  assert_true(
    native_local_bootstrap_profile_allowed(
      standard, "account.json", true, false, true,
    ),
  )
  // An operator-provided account file has no staged Product original.
  assert_false(
    native_local_bootstrap_profile_allowed(
      standard, "account.json", true, false, false,
    ),
  )
  // Reopening must still go through the existing retained SDK check.
  for staged in [false, true] {
    assert_false(
      native_local_bootstrap_profile_allowed(
        standard, "account.json", true, true, staged,
      ),
    )
  }
  assert_false(
    native_local_bootstrap_profile_allowed(
      standard, "account.json", false, false, true,
    ),
  )
  assert_false(
    native_local_bootstrap_profile_allowed(
      standard, "operator-account.json", true, false, true,
    ),
  )
}

///|
test "Mock bootstrap keeps its existing staged and retained selections" {
  let mock = @authorization.local_mock_profile_identity()
  assert_true(
    native_local_bootstrap_profile_allowed(
      mock, "account.json", true, false, true,
    ),
  )
  assert_true(
    native_local_bootstrap_profile_allowed(
      mock, "account.json", true, true, false,
    ),
  )
  assert_false(
    native_local_bootstrap_profile_allowed(
      mock, "account.json", true, false, false,
    ),
  )
}

///|
test "product capture retains missing current Read refusal without legacy fallback" {
  let path = product_test_parent("product-scoped-refused-parent")
  let capture = prepare_native_local_product_configuration_capture_in_current_read_context(
    path, "never-created", 128,
  ).unwrap()
  let files = [("account.json", b"{}")]
  assert_true(
    capture.stage_installation_configuration(files)
    is Err(Filesystem(@filesystem.RootOpen(_))),
  )
  assert_true(capture.original.parent is None)
  assert_true(capture.original.root is None)
  assert_true(capture.original.lock is None)
  assert_true(capture.original.root_acquisition is Some(_))
  assert_true(
    capture.stage_installation_configuration(files)
    is Err(Filesystem(@filesystem.RootOpen(_))),
  )
  capture.close().unwrap()
  capture.close().unwrap()
  assert_true(capture.descriptor_cleanup_acknowledged())
  let parent = @filesystem.open_private_root(path).unwrap()
  assert_eq(
    parent.inspect_generation("product-initialization.json").unwrap(),
    None,
  )
  assert_eq(parent.inspect_directory("never-created").unwrap(), None)
  parent.close().unwrap()
}

///|
test "explicit initial adoption capture keeps missing scope failure in its original holder" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let capture = prepare_native_local_initial_adoption_capture_in_current_read_context(
    {
      parent_path: path,
      state_name: "initial-capture-not-created",
      source_path: path,
      source_name: "not-read.account.json",
      account_id: "operator",
      configuration_files: [],
      managed_root_path: None,
    },
    epoch_test_crypto(),
    128,
  ).unwrap()
  assert_false(capture.existing_only)
  let reply = capture.open()
  assert_true(
    reply.issue() is Some(AdoptionOriginal(Filesystem(@filesystem.RootOpen(_)))),
  )
  assert_true(capture.original.source_root is None)
  assert_true(capture.original.parent is None)
  assert_true(capture.original.lock is None)
  assert_true(capture.close().issue() is None)
  assert_true(capture.close().issue() is None)
  let parent = @filesystem.open_private_root(path).unwrap()
  assert_eq(
    parent.inspect_directory("initial-capture-not-created").unwrap(),
    None,
  )
  parent.close().unwrap()
}
