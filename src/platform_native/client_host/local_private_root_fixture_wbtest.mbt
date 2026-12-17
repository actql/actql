///|
#cfg(target="native")
fn open_private_host_test_root() -> @filesystem.Root {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  @filesystem.open_private_root(path).unwrap()
}

///|
#cfg(target="js")
fn open_private_host_test_root() -> @filesystem.Root {
  let path = create_epoch_test_directory()
  let opener = @filesystem.managed_local_root_opener(
    @node_filesystem.node_local_filesystem(),
  )
  opener(path, true, 128).unwrap()
}
