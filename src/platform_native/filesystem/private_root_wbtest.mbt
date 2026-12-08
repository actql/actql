///|
#borrow(root)
extern "C" fn test_private_mode(root : Root, mode : Int32) -> Bool = "actql_native_filesystem_test_private_mode"

///|
test "Native private Host root binds actual custody and rejects broad or aliased roots" {
  let private_path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let broad_path = @env.get_env_var("ACTQL_TEST_NATIVE_BROAD_ROOT").unwrap()
  let alias_path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ALIAS").unwrap()
  let root = open_private_root(private_path).unwrap()
  let original = root.private_ownership().unwrap()
  assert_eq(root.private_ownership().unwrap(), original)
  assert_eq(
    open_root(private_path).unwrap().private_ownership().unwrap(),
    original,
  )
  assert_true(open_root(broad_path) is Ok(_))
  assert_true(open_private_root(broad_path) is Err(RootOpen(_)))
  assert_true(
    open_root(broad_path).unwrap().private_ownership() is Err(RootOpen(_)),
  )
  assert_true(open_private_root(alias_path) is Err(RootOpen(_)))
  assert_true(open_private_root(alias_path + "/") is Err(RootOpen(_)))
  assert_true(open_private_root(alias_path + "/nested") is Err(RootOpen(_)))
  assert_true(open_private_root(private_path + "/.") is Err(RootOpen(_)))
  assert_true(
    open_private_root(private_path + "/../private") is Err(RootOpen(_)),
  )
  assert_true(
    open_private_root(private_path + "\u{0000}ignored") is Err(RootOpen(_)),
  )
}

///|
test "Native private Host root refuses an extended ACL despite private POSIX mode" {
  if @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ACL_ROOT") is Some(path) {
    assert_true(open_root(path) is Ok(_))
    assert_true(open_private_root(path) is Err(RootOpen(_)))
    assert_true(
      open_root(path).unwrap().private_ownership() is Err(RootOpen(_)),
    )
  }
}

///|
test "Native private Host root rechecks current privacy before reuse" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let original = root.private_ownership().unwrap()
  assert_true(test_private_mode(root, 0o750))
  let denied = root.private_ownership()
  let denied_open = open_private_root(path)
  // Restore this fixture's mode even if the independent refusal expectation fails.
  assert_true(test_private_mode(root, 0o700))
  assert_true(denied is Err(RootOpen(_)))
  assert_true(denied_open is Err(RootOpen(_)))
  assert_eq(root.private_ownership().unwrap(), original)
}

///|
test "Native private Host root loses custody when the pinned directory is removed" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let original = root.create_directory("retired-private-root").unwrap()
  let held = root.open_child("retired-private-root").unwrap()
  assert_eq(held.private_ownership().unwrap(), original)
  assert_true(root.remove_directory("retired-private-root", original).unwrap())
  assert_true(held.private_ownership() is Err(RootOpen(_)))
  let replacement = root.create_directory("retired-private-root").unwrap()
  assert_false(replacement == original)
  assert_true(held.private_ownership() is Err(RootOpen(_)))
  assert_eq(
    root
    .open_child("retired-private-root")
    .unwrap()
    .private_ownership()
    .unwrap(),
    replacement,
  )
  assert_true(
    root.remove_directory("retired-private-root", replacement).unwrap(),
  )
}

///|
test "Native bootstrap parent permits broad read bits without weakening private ownership" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_BROAD_ROOT").unwrap()
  let root = open_root(path).unwrap()
  let original = root.bootstrap_parent_ownership().unwrap()
  assert_eq(root.bootstrap_parent_ownership().unwrap(), original)
  assert_true(root.private_ownership() is Err(RootOpen(_)))
  let child = root.create_directory("bootstrap-child").unwrap()
  assert_eq(
    root.open_child("bootstrap-child").unwrap().private_ownership().unwrap(),
    child,
  )
  assert_eq(root.bootstrap_parent_ownership().unwrap(), original)
  assert_true(root.remove_directory("bootstrap-child", child).unwrap())
}

///|
test "Native original directory flock shares only the same physical Root and retires on close" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let parent = open_private_root(path).unwrap()
  let ownership = parent.create_directory("canonical-dir-lock").unwrap()
  let other = parent.create_directory("foreign-dir-lock").unwrap()
  let held = parent.open_child("canonical-dir-lock").unwrap()
  let refused = parent.open_child("canonical-dir-lock").unwrap()
  let independent = parent.open_child("foreign-dir-lock").unwrap()
  assert_true(held.lock_original_directory(other) is Err(Lock(_)))
  held.lock_original_directory(ownership).unwrap()
  assert_true(refused.lock_original_directory(ownership) is Err(Lock(_)))
  independent.lock_original_directory(other).unwrap()
  assert_true(held.lock_original_directory(ownership) is Err(Lock(_)))
  held.close().unwrap()
  assert_true(refused.lock_original_directory(ownership) is Err(Lock(_)))
  refused.close().unwrap()
  let succeeding = parent.open_child("canonical-dir-lock").unwrap()
  succeeding.lock_original_directory(ownership).unwrap()
  succeeding.close().unwrap()
  independent.close().unwrap()
  parent.close().unwrap()
}

///|
test "Native retained directories share the original flock and exclude initialization" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let parent = open_private_root(path).unwrap()
  let name = "canonical-dir-shared"
  let ownership = parent.create_directory(name).unwrap()
  let wrong = parent.create_directory("canonical-dir-shared-foreign").unwrap()
  let first = parent.open_child(name).unwrap()
  assert_true(first.lock_original_directory(wrong, shared=true) is Err(Lock(_)))
  first.lock_original_directory(ownership, shared=true).unwrap()
  let second = parent.open_child(name).unwrap()
  second.lock_original_directory(ownership, shared=true).unwrap()
  let blocked = parent.open_child(name).unwrap()
  assert_true(blocked.lock_original_directory(ownership) is Err(Lock(_)))
  blocked.close().unwrap()
  first.close().unwrap()
  let blocked = parent.open_child(name).unwrap()
  assert_true(blocked.lock_original_directory(ownership) is Err(Lock(_)))
  blocked.close().unwrap()
  second.close().unwrap()
  let initializer = parent.open_child(name).unwrap()
  initializer.lock_original_directory(ownership).unwrap()
  let reader = parent.open_child(name).unwrap()
  assert_true(
    reader.lock_original_directory(ownership, shared=true) is Err(Lock(_)),
  )
  reader.close().unwrap()
  initializer.close().unwrap()
  parent.close().unwrap()
}
