///|
test "Native directory removal confirms parent durability on an absent retry" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let name = "directory-removal-sync"
  let identity = root.create_directory(name).unwrap()
  test_fail_root_sync(root, 2)
  assert_true(root.remove_directory(name, identity) is Err(Cleanup(_)))
  assert_true(root.inspect_directory(name).unwrap() is None)
  assert_true(root.remove_directory(name, identity) is Err(Cleanup(_)))
  assert_true(root.remove_directory(name, identity).unwrap())
  root.close().unwrap()
}
